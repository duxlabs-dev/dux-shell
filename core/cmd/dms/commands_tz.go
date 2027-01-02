package main

import (
	"errors"
	"fmt"
	"strconv"

	"github.com/ringsaturn/tzf"
	"github.com/spf13/cobra"
)

var tzCmd = &cobra.Command{
	Use:          "tz <latitude> <longitude>",
	Short:        "Print the IANA time zone for a coordinate",
	Args:         cobra.ExactArgs(2),
	SilenceUsage: true,
	Hidden:       true,
	// Negative coordinates would otherwise parse as flags.
	DisableFlagParsing: true,
	RunE: func(cmd *cobra.Command, args []string) error {
		lat, err := strconv.ParseFloat(args[0], 64)
		if err != nil {
			return fmt.Errorf("invalid latitude %q", args[0])
		}
		lon, err := strconv.ParseFloat(args[1], 64)
		if err != nil {
			return fmt.Errorf("invalid longitude %q", args[1])
		}
		finder, err := tzf.NewDefaultFinder()
		if err != nil {
			return err
		}
		zone, err := lookupTimezone(finder, lat, lon)
		if err != nil {
			return err
		}
		fmt.Fprintln(cmd.OutOrStdout(), zone)
		return nil
	},
}

func lookupTimezone(finder tzf.F, lat, lon float64) (string, error) {
	if lat < -90 || lat > 90 || lon < -180 || lon > 180 {
		return "", errors.New("coordinate out of range")
	}
	zone := finder.GetTimezoneName(lon, lat)
	if zone == "" {
		return "", errors.New("no time zone for this coordinate")
	}
	return zone, nil
}
