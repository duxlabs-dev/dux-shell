package freedesktop

import (
	"bytes"
	"errors"
	"fmt"
	"image"
	_ "image/jpeg"
	"image/png"
	"io"
	"os"

	"github.com/godbus/dbus/v5"
	"golang.org/x/image/draw"
	_ "golang.org/x/image/webp"
)

const iconSize = 256

func (m *Manager) SetIconFile(iconPath string) error {
	if !m.state.Accounts.Available || m.accountsObj == nil {
		return fmt.Errorf("accounts service not available")
	}

	stagedPath, cleanup, err := stageIconFile(iconPath)
	if err != nil {
		return err
	}
	defer cleanup()

	err = m.accountsObj.Call(dbusAccountsUserInterface+".SetIconFile", 0, stagedPath).Err
	if err != nil {
		return fmt.Errorf("failed to set icon file: %w", err)
	}

	m.updateAccountsState()
	return nil
}

// accounts-daemon stats the icon as root before copying it into its own
// store, which fails on FUSE mounts (no allow_other) and root_squash NFS.
// Hand it a copy on a path root can read; the daemon keeps its own copy, so
// the staged file is removed once the call returns.
func stageIconFile(iconPath string) (string, func(), error) {
	noop := func() {}
	if iconPath == "" {
		return "", noop, nil
	}

	src, err := os.Open(iconPath)
	if err != nil {
		return "", noop, fmt.Errorf("failed to open icon file: %w", err)
	}
	defer src.Close()

	tmp, err := os.CreateTemp("", "dms-profile-icon-*")
	if err != nil {
		return "", noop, fmt.Errorf("failed to stage icon file: %w", err)
	}
	cleanup := func() { os.Remove(tmp.Name()) }

	if err := writeIcon(tmp, src); err != nil {
		tmp.Close()
		cleanup()
		return "", noop, fmt.Errorf("failed to stage icon file: %w", err)
	}
	if err := tmp.Close(); err != nil {
		cleanup()
		return "", noop, fmt.Errorf("failed to stage icon file: %w", err)
	}

	return tmp.Name(), cleanup, nil
}

func writeIcon(dst io.Writer, src io.Reader) error {
	data, err := io.ReadAll(src)
	if err != nil {
		return err
	}

	img, _, err := image.Decode(bytes.NewReader(data))
	if err != nil {
		_, err = dst.Write(data)
		return err
	}
	b := img.Bounds()
	shortest := min(b.Dx(), b.Dy())
	if shortest <= iconSize {
		_, err = dst.Write(data)
		return err
	}

	out := image.NewRGBA(image.Rect(0, 0, b.Dx()*iconSize/shortest, b.Dy()*iconSize/shortest))
	draw.CatmullRom.Scale(out, out.Bounds(), img, b, draw.Src, nil)
	return png.Encode(dst, out)
}

func (m *Manager) SetRealName(name string) error {
	if !m.state.Accounts.Available || m.accountsObj == nil {
		return fmt.Errorf("accounts service not available")
	}

	err := m.accountsObj.Call(dbusAccountsUserInterface+".SetRealName", 0, name).Err
	if err != nil {
		return fmt.Errorf("failed to set real name: %w", err)
	}

	m.updateAccountsState()
	return nil
}

func (m *Manager) SetEmail(email string) error {
	if !m.state.Accounts.Available || m.accountsObj == nil {
		return fmt.Errorf("accounts service not available")
	}

	err := m.accountsObj.Call(dbusAccountsUserInterface+".SetEmail", 0, email).Err
	if err != nil {
		return fmt.Errorf("failed to set email: %w", err)
	}

	m.updateAccountsState()
	return nil
}

func (m *Manager) SetLanguage(language string) error {
	if !m.state.Accounts.Available || m.accountsObj == nil {
		return fmt.Errorf("accounts service not available")
	}

	err := m.accountsObj.Call(dbusAccountsUserInterface+".SetLanguage", 0, language).Err
	if err != nil {
		return fmt.Errorf("failed to set language: %w", err)
	}

	m.updateAccountsState()
	return nil
}

func (m *Manager) SetLocation(location string) error {
	if !m.state.Accounts.Available || m.accountsObj == nil {
		return fmt.Errorf("accounts service not available")
	}

	err := m.accountsObj.Call(dbusAccountsUserInterface+".SetLocation", 0, location).Err
	if err != nil {
		return fmt.Errorf("failed to set location: %w", err)
	}

	m.updateAccountsState()
	return nil
}

// accountsUser looks a user up by name; flags go to FindUserByName.
func (m *Manager) accountsUser(username string, flags dbus.Flags) (dbus.BusObject, error) {
	if m.systemConn == nil {
		return nil, fmt.Errorf("accounts service not available")
	}

	accountsManager := m.systemConn.Object(dbusAccountsDest, dbus.ObjectPath(dbusAccountsPath))

	var userPath dbus.ObjectPath
	err := accountsManager.Call(dbusAccountsInterface+".FindUserByName", flags, username).Store(&userPath)
	if err != nil {
		return nil, fmt.Errorf("user not found: %w", err)
	}

	return m.systemConn.Object(dbusAccountsDest, userPath), nil
}

func (m *Manager) GetUserIconFile(username string) (string, error) {
	userObj, err := m.accountsUser(username, 0)
	if err != nil {
		return "", err
	}

	variant, err := userObj.GetProperty(dbusAccountsUserInterface + ".IconFile")
	if err != nil {
		return "", err
	}

	var iconFile string
	if err := variant.Store(&iconFile); err != nil {
		return "", err
	}

	return iconFile, nil
}

// GetUser reads another account's avatar and lock state. An icon file that is
// only the icons directory means no avatar and is returned as "".
func (m *Manager) GetUser(username string) (UserInfo, error) {
	userObj, err := m.accountsUser(username, dbus.FlagNoAutoStart)
	if err != nil {
		var dbusErr dbus.Error
		if errors.As(err, &dbusErr) && (dbusErr.Name == "org.freedesktop.DBus.Error.ServiceUnknown" || dbusErr.Name == "org.freedesktop.DBus.Error.NameHasNoOwner") {
			return UserInfo{}, fmt.Errorf("accounts service not available")
		}
		return UserInfo{}, err
	}

	var props map[string]dbus.Variant
	err = userObj.Call("org.freedesktop.DBus.Properties.GetAll", dbus.FlagNoAutoStart, dbusAccountsUserInterface).Store(&props)
	if err != nil {
		return UserInfo{}, fmt.Errorf("failed to read user: %w", err)
	}

	var info UserInfo
	if v, ok := props["IconFile"]; ok {
		if err := v.Store(&info.IconFile); err != nil {
			return UserInfo{}, fmt.Errorf("failed to read user: %w", err)
		}
	}
	if v, ok := props["Locked"]; ok {
		if err := v.Store(&info.Locked); err != nil {
			return UserInfo{}, fmt.Errorf("failed to read user: %w", err)
		}
	}
	if info.IconFile == accountsIconsDir {
		info.IconFile = ""
	}
	return info, nil
}
