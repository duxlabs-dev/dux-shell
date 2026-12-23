package network

import (
	"bufio"
	"cmp"
	"context"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"regexp"
	"strings"
	"syscall"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/log"
)

type openConnectAuthResult struct {
	Cookie      string
	Host        string
	User        string
	Fingerprint string
	ConnectURL  string
	Resolve     string
	// pendingSave is queued by runBrowserLogin unless the login was cancelled.
	pendingSave *pendingVPNCredentials
}

type openConnectAuthError struct {
	cause      error
	serverCert string
	needsInput bool
}

func (e *openConnectAuthError) Error() string {
	return fmt.Sprintf("openconnect --authenticate failed: %v", e.cause)
}

func (e *openConnectAuthError) Unwrap() error {
	return e.cause
}

// gp-saml-gui prints the cookie on both stdout and stderr, so neither is logged
// and only a stderr line saying why it failed goes into the error.
var gpSamlFailureLine = regexp.MustCompile(`^(\S+: error: |Login window closed by user|[\w.]+(Error|Exception): )|cannot open display`)

// runGlobalProtectSAMLAuth handles GlobalProtect SAML/SSO authentication using gp-saml-gui.
// Only supports protocol=gp. Other protocols need their own implementations.
func (b *NetworkManagerBackend) runGlobalProtectSAMLAuth(ctx context.Context, gateway, protocol string) (*openConnectAuthResult, error) {
	if gateway == "" {
		return nil, fmt.Errorf("GP SAML auth: gateway is empty")
	}
	if protocol != "gp" {
		return nil, fmt.Errorf("only GlobalProtect (protocol=gp) SAML is supported, got: %s", protocol)
	}

	log.Infof("[GP-SAML] Starting GlobalProtect SAML authentication with gp-saml-gui for gateway=%s", gateway)

	gpSamlPath, err := exec.LookPath("gp-saml-gui")
	if err != nil {
		return nil, fmt.Errorf("GlobalProtect SAML requires gp-saml-gui (install: pip install gp-saml-gui): %w", err)
	}

	args := []string{
		"--gateway",
		"--allow-insecure-crypto",
		gateway,
	}

	cmd := exec.CommandContext(ctx, gpSamlPath, args...)
	// Its WebKit helpers inherit stdout and would keep the reader below
	// blocked after gp-saml-gui itself is killed, so kill the whole group.
	cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	cmd.Cancel = func() error {
		return syscall.Kill(-cmd.Process.Pid, syscall.SIGKILL)
	}

	stdout, err := cmd.StdoutPipe()
	if err != nil {
		return nil, fmt.Errorf("GP SAML auth: failed to create stdout pipe: %w", err)
	}

	stderr := &cappedBuffer{max: 64 << 10}
	cmd.Stderr = stderr
	// Bounds Wait when a child outside the group still holds stderr.
	cmd.WaitDelay = 2 * time.Second

	if err := cmd.Start(); err != nil {
		return nil, fmt.Errorf("GP SAML auth: failed to start gp-saml-gui: %w", err)
	}

	result := &openConnectAuthResult{Host: gateway}

	scanner := bufio.NewScanner(stdout)
	for scanner.Scan() {
		line := scanner.Text()
		switch {
		case strings.HasPrefix(line, "COOKIE="):
			result.Cookie = unshellQuote(strings.TrimPrefix(line, "COOKIE="))
		case strings.HasPrefix(line, "HOST="):
			result.Host = unshellQuote(strings.TrimPrefix(line, "HOST="))
		case strings.HasPrefix(line, "USER="):
			result.User = unshellQuote(strings.TrimPrefix(line, "USER="))
		case strings.HasPrefix(line, "FINGERPRINT="):
			result.Fingerprint = unshellQuote(strings.TrimPrefix(line, "FINGERPRINT="))
		default:
			parseGPSamlFromCommandLine(line, result)
		}
	}

	if err := cmd.Wait(); err != nil {
		if ctx.Err() != nil {
			return nil, fmt.Errorf("GP SAML auth timed out or was cancelled: %w", ctx.Err())
		}
		if result.Cookie == "" {
			var reason string
			for line := range strings.SplitSeq(stderr.String(), "\n") {
				if gpSamlFailureLine.MatchString(line) {
					reason = line
				}
			}
			return nil, fmt.Errorf("GP SAML auth failed: %w: %s", err, cmp.Or(reason, "gp-saml-gui gave no known reason"))
		}
		log.Warnf("[GP-SAML] gp-saml-gui exited with error but cookie was captured: %v", err)
	}

	if result.Cookie == "" {
		return nil, fmt.Errorf("GP SAML auth: no cookie in gp-saml-gui output")
	}

	log.Infof("[GP-SAML] Got prelogin-cookie from gp-saml-gui, converting to openconnect cookie via --authenticate")

	// Convert prelogin-cookie to full openconnect cookie format
	ocResult, err := convertGPPreloginCookie(ctx, gateway, result.Cookie, result.User)
	if err != nil {
		return nil, fmt.Errorf("GP SAML auth: failed to convert prelogin-cookie: %w", err)
	}

	result.Cookie = ocResult.Cookie
	result.Host = ocResult.Host
	result.Fingerprint = ocResult.Fingerprint

	log.Infof("[GP-SAML] Authentication successful: user=%s, host=%s, cookie_len=%d, has_fingerprint=%v",
		result.User, result.Host, len(result.Cookie), result.Fingerprint != "")
	return result, nil
}

func convertGPPreloginCookie(ctx context.Context, gateway, preloginCookie, user string) (*openConnectAuthResult, error) {
	return runOpenConnectAuthenticate(ctx, []string{
		"--protocol=gp",
		"--usergroup=gateway:prelogin-cookie",
		"--user=" + user,
		"--passwd-on-stdin",
		"--allow-insecure-crypto",
		"--authenticate",
		gateway,
	}, preloginCookie)
}

func runOpenConnectPasswordAuth(
	ctx context.Context,
	data map[string]string,
	username, password, trustedCerts string,
) (*openConnectAuthResult, error) {
	gateway := data["gateway"]
	if gateway == "" {
		return nil, fmt.Errorf("OpenConnect gateway is empty")
	}
	if username == "" || password == "" {
		return nil, fmt.Errorf("OpenConnect username and password are required")
	}

	protocol := cmp.Or(data["protocol"], "anyconnect")
	args := []string{
		"--protocol=" + protocol,
		"--user=" + username,
		"--passwd-on-stdin",
		"--non-inter",
	}
	if usergroup := data["usergroup"]; usergroup != "" {
		args = append(args, "--usergroup="+usergroup)
	}
	pins := serverCertPins(trustedCerts)
	for _, pin := range pins {
		args = append(args, "--servercert="+pin)
	}
	args = append(args, "--authenticate", gateway)

	result, err := runOpenConnectAuthenticate(ctx, args, password)
	if err != nil {
		return result, err
	}
	// NetworkManager-openconnect's own dialog hands back the connect URL and resolved address.
	result.Host = gateway
	if protocol == "fortinet" {
		result.Resolve = ""
	} else if result.ConnectURL != "" {
		result.Host = result.ConnectURL
	}
	// With several pins only openconnect's FINGERPRINT says which node answered.
	if result.Fingerprint == "" && len(pins) == 1 {
		result.Fingerprint = pins[0]
	}
	return result, nil
}

func runOpenConnectAuthenticate(ctx context.Context, args []string, secret string) (*openConnectAuthResult, error) {
	ocPath, err := exec.LookPath("openconnect")
	if err != nil {
		return nil, fmt.Errorf("openconnect not found: %w", err)
	}

	cmd := exec.CommandContext(ctx, ocPath, args...)
	cmd.Stdin = strings.NewReader(secret + "\n")
	// Untranslated messages, so the non-interactive input error below matches.
	cmd.Env = append(os.Environ(), "LANGUAGE=en")

	output, err := cmd.CombinedOutput()
	result := parseOpenConnectAuthenticateOutput(string(output))
	serverCert := suggestedOpenConnectServerCert(string(output))
	if err != nil {
		if ctx.Err() != nil {
			return nil, fmt.Errorf("openconnect authentication timed out or was cancelled: %w", ctx.Err())
		}
		return nil, &openConnectAuthError{
			cause:      err,
			serverCert: serverCert,
			needsInput: strings.Contains(string(output), "User input required in non-interactive mode"),
		}
	}
	if result.Cookie == "" {
		return nil, &openConnectAuthError{
			cause:      errors.New("no COOKIE in command output"),
			serverCert: serverCert,
		}
	}

	log.Infof("[OpenConnect] Authentication successful: cookie_len=%d, host=%s, has_fingerprint=%v",
		len(result.Cookie), result.Host, result.Fingerprint != "")

	return result, nil
}

func parseOpenConnectAuthenticateOutput(output string) *openConnectAuthResult {
	result := &openConnectAuthResult{}
	for line := range strings.SplitSeq(output, "\n") {
		line = strings.TrimSpace(line)
		switch {
		case strings.HasPrefix(line, "COOKIE="):
			result.Cookie = unshellQuote(strings.TrimPrefix(line, "COOKIE="))
		case strings.HasPrefix(line, "HOST="):
			result.Host = unshellQuote(strings.TrimPrefix(line, "HOST="))
		case strings.HasPrefix(line, "FINGERPRINT="):
			result.Fingerprint = unshellQuote(strings.TrimPrefix(line, "FINGERPRINT="))
		case strings.HasPrefix(line, "CONNECT_URL="):
			result.ConnectURL = unshellQuote(strings.TrimPrefix(line, "CONNECT_URL="))
			if result.ConnectURL != "" && result.Host == "" {
				result.Host = result.ConnectURL
			}
		case strings.HasPrefix(line, "RESOLVE="):
			result.Resolve = unshellQuote(strings.TrimPrefix(line, "RESOLVE="))
		}
	}
	return result
}

func unshellQuote(s string) string {
	if len(s) >= 2 {
		if (s[0] == '\'' && s[len(s)-1] == '\'') ||
			(s[0] == '"' && s[len(s)-1] == '"') {
			return s[1 : len(s)-1]
		}
	}
	return s
}

func parseGPSamlFromCommandLine(line string, result *openConnectAuthResult) {
	if !strings.Contains(line, "openconnect") {
		return
	}

	for part := range strings.FieldsSeq(line) {
		switch {
		case strings.HasPrefix(part, "--cookie="):
			if result.Cookie == "" {
				result.Cookie = strings.TrimPrefix(part, "--cookie=")
			}
		case strings.HasPrefix(part, "--servercert="):
			if result.Fingerprint == "" {
				result.Fingerprint = strings.TrimPrefix(part, "--servercert=")
			}
		case strings.HasPrefix(part, "--user="):
			if result.User == "" {
				result.User = strings.TrimPrefix(part, "--user=")
			}
		}
	}
}
