//go:build !linux

package registries

import "errors"

func exchange(a, b string) error {
	return errors.ErrUnsupported
}
