package utils

import "encoding/json"

// UnmarshalExact decodes a JSON object into fields by their exact names. encoding/json alone
// also takes a key that differs in case, which the shell's JavaScript does not see.
func UnmarshalExact(data []byte, fields map[string]any) error {
	var object map[string]json.RawMessage
	if err := json.Unmarshal(data, &object); err != nil {
		return err
	}
	for name, field := range fields {
		raw, ok := object[name]
		if !ok {
			continue
		}
		if err := json.Unmarshal(raw, field); err != nil {
			return err
		}
	}
	return nil
}
