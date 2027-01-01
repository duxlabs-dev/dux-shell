package freedesktop

import (
	"bytes"
	"encoding/json"
	"errors"
	"net"
	"os"
	"path/filepath"
	"sync"
	"testing"
	"time"

	"github.com/duxlabs-dev/dux-go/ipc"
	mockdbus "github.com/duxlabs-dev/dux-shell/core/internal/mocks/github.com/godbus/dbus/v5"
	"github.com/duxlabs-dev/dux-shell/core/internal/server/models"
	"github.com/godbus/dbus/v5"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/mock"
	"github.com/stretchr/testify/require"
)

type mockNetConn struct {
	net.Conn
	readBuf  *bytes.Buffer
	writeBuf *bytes.Buffer
	closed   bool
}

func newMockNetConn() *mockNetConn {
	return &mockNetConn{
		readBuf:  &bytes.Buffer{},
		writeBuf: &bytes.Buffer{},
	}
}

func (m *mockNetConn) Read(b []byte) (n int, err error) {
	return m.readBuf.Read(b)
}

func (m *mockNetConn) Write(b []byte) (n int, err error) {
	return m.writeBuf.Write(b)
}

func (m *mockNetConn) Close() error {
	m.closed = true
	return nil
}

func (m *mockNetConn) SetWriteDeadline(t time.Time) error { return nil }

func mockGetAllAccountsProperties() *dbus.Call {
	props := map[string]dbus.Variant{
		"IconFile":      dbus.MakeVariant("/path/to/icon.png"),
		"RealName":      dbus.MakeVariant("Test"),
		"UserName":      dbus.MakeVariant("test"),
		"AccountType":   dbus.MakeVariant(int32(0)),
		"HomeDirectory": dbus.MakeVariant("/home/test"),
		"Shell":         dbus.MakeVariant("/bin/bash"),
		"Email":         dbus.MakeVariant(""),
		"Language":      dbus.MakeVariant(""),
		"Location":      dbus.MakeVariant(""),
		"Locked":        dbus.MakeVariant(false),
		"PasswordMode":  dbus.MakeVariant(int32(1)),
	}
	return &dbus.Call{Err: nil, Body: []any{props}}
}

func TestHandleSetIconFile(t *testing.T) {
	t.Run("successful set icon file", func(t *testing.T) {
		iconPath := filepath.Join(t.TempDir(), "icon.png")
		require.NoError(t, os.WriteFile(iconPath, []byte("image-bytes"), 0o600))

		mockAccountsObj := mockdbus.NewMockBusObject(t)
		mockCall := &dbus.Call{Err: nil}
		stagedCopy := mock.MatchedBy(func(path string) bool {
			if path == iconPath {
				return false
			}
			data, err := os.ReadFile(path)
			return err == nil && string(data) == "image-bytes"
		})
		mockAccountsObj.EXPECT().Call("org.freedesktop.Accounts.User.SetIconFile", dbus.Flags(0), stagedCopy).Return(mockCall)
		mockAccountsObj.EXPECT().CallWithContext(mock.Anything, "org.freedesktop.DBus.Properties.GetAll", dbus.Flags(0), "org.freedesktop.Accounts.User").Return(mockGetAllAccountsProperties())

		manager := &Manager{
			state: &FreedeskState{
				Accounts: AccountsState{
					Available: true,
				},
			},
			stateMutex:  sync.RWMutex{},
			accountsObj: mockAccountsObj,
		}

		mc := newMockNetConn()
		conn := ipc.NewConnWriter(mc)
		req := ipc.Request{
			ID:     123,
			Method: "freedesktop.accounts.setIconFile",
			Params: map[string]any{
				"path": iconPath,
			},
		}

		handleSetIconFile(conn, req, manager)

		var resp ipc.Response[models.SuccessResult]
		err := json.NewDecoder(mc.writeBuf).Decode(&resp)
		require.NoError(t, err)

		assert.Equal(t, 123, resp.ID)
		assert.Empty(t, resp.Error)
		require.NotNil(t, resp.Result)
		assert.True(t, resp.Result.Success)
		assert.Equal(t, "icon file set", resp.Result.Message)
	})
}

type fakeBus struct {
	dbus.BusObject
	objs map[dbus.ObjectPath]dbus.BusObject
}

func (f fakeBus) Object(_ string, path dbus.ObjectPath) dbus.BusObject { return f.objs[path] }

func TestHandleGetUser(t *testing.T) {
	const userPath = dbus.ObjectPath("/org/freedesktop/Accounts/User1001")
	props := func(icon string, locked bool) *dbus.Call {
		return &dbus.Call{Body: []any{map[string]dbus.Variant{
			"IconFile": dbus.MakeVariant(icon),
			"Locked":   dbus.MakeVariant(locked),
		}}}
	}

	tests := []struct {
		name      string
		noConn    bool
		findCall  *dbus.Call
		getAll    *dbus.Call
		wantErr   string
		wantIcon  string
		wantLocks bool
	}{
		{name: "known user", findCall: &dbus.Call{Body: []any{userPath}}, getAll: props("/var/lib/AccountsService/icons/alice", true), wantIcon: "/var/lib/AccountsService/icons/alice", wantLocks: true},
		{name: "icons directory only", findCall: &dbus.Call{Body: []any{userPath}}, getAll: props("/var/lib/AccountsService/icons/", false), wantIcon: ""},
		{name: "unknown user", findCall: &dbus.Call{Err: errors.New("no such user")}, wantErr: "user not found"},
		{name: "accounts service not running", findCall: &dbus.Call{Err: dbus.Error{Name: "org.freedesktop.DBus.Error.ServiceUnknown"}}, wantErr: "accounts service not available"},
		{name: "accounts service has no owner", findCall: &dbus.Call{Err: dbus.Error{Name: "org.freedesktop.DBus.Error.NameHasNoOwner"}}, wantErr: "accounts service not available"},
		{name: "wrongly typed Locked", findCall: &dbus.Call{Body: []any{userPath}}, getAll: &dbus.Call{Body: []any{map[string]dbus.Variant{"Locked": dbus.MakeVariant("no")}}}, wantErr: "failed to read user"},
		{name: "no system connection", noConn: true, wantErr: "no system bus connection"},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			manager := &Manager{}
			if tt.noConn {
				t.Setenv("DBUS_SYSTEM_BUS_ADDRESS", "unix:path=/nonexistent")
			} else {
				mgrObj := mockdbus.NewMockBusObject(t)
				mgrObj.EXPECT().Call("org.freedesktop.Accounts.FindUserByName", dbus.FlagNoAutoStart, "alice").Return(tt.findCall)
				objs := map[dbus.ObjectPath]dbus.BusObject{dbus.ObjectPath(dbusAccountsPath): mgrObj}
				if tt.getAll != nil {
					userObj := mockdbus.NewMockBusObject(t)
					userObj.EXPECT().Call("org.freedesktop.DBus.Properties.GetAll", dbus.FlagNoAutoStart, "org.freedesktop.Accounts.User").Return(tt.getAll)
					objs[userPath] = userObj
				}
				manager.systemConn = fakeBus{objs: objs}
			}

			mc := newMockNetConn()
			handleGetUser(ipc.NewConnWriter(mc), ipc.Request{ID: 7, Method: "freedesktop.accounts.getUser", Params: map[string]any{"username": "alice"}}, manager)

			var resp ipc.Response[map[string]any]
			require.NoError(t, json.NewDecoder(mc.writeBuf).Decode(&resp))
			if tt.wantErr != "" {
				assert.Contains(t, resp.Error, tt.wantErr)
				return
			}
			assert.Empty(t, resp.Error)
			assert.Equal(t, tt.wantIcon, (*resp.Result)["iconFile"])
			assert.Equal(t, tt.wantLocks, (*resp.Result)["locked"])
		})
	}
}

func TestGetUserIconFileStartsAccountsService(t *testing.T) {
	const userPath = dbus.ObjectPath("/org/freedesktop/Accounts/User1001")
	mgrObj := mockdbus.NewMockBusObject(t)
	mgrObj.EXPECT().Call("org.freedesktop.Accounts.FindUserByName", dbus.Flags(0), "alice").Return(&dbus.Call{Body: []any{userPath}})
	userObj := mockdbus.NewMockBusObject(t)
	userObj.EXPECT().GetProperty("org.freedesktop.Accounts.User.IconFile").Return(dbus.MakeVariant("/icon"), nil)
	manager := &Manager{systemConn: fakeBus{objs: map[dbus.ObjectPath]dbus.BusObject{dbus.ObjectPath(dbusAccountsPath): mgrObj, userPath: userObj}}}

	icon, err := manager.GetUserIconFile("alice")
	require.NoError(t, err)
	assert.Equal(t, "/icon", icon)

	mgrObj = mockdbus.NewMockBusObject(t)
	mgrObj.EXPECT().Call("org.freedesktop.Accounts.FindUserByName", dbus.Flags(0), "alice").Return(&dbus.Call{Err: dbus.Error{Name: "org.freedesktop.DBus.Error.ServiceUnknown"}})
	manager = &Manager{systemConn: fakeBus{objs: map[dbus.ObjectPath]dbus.BusObject{dbus.ObjectPath(dbusAccountsPath): mgrObj}}}
	_, err = manager.GetUserIconFile("alice")
	assert.ErrorContains(t, err, "user not found")
}
