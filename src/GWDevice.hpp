// GWDevice.hpp - hardware identifier rotation.
//
// CounterFlame sends a device identity in its auth payload: the anonymous auth
// object carries <DeviceId> and <DeviceModel> fields (dump TypeDefIndex 2), and
// Unity fills DeviceId from SystemInfo.deviceUniqueIdentifier, which on iOS is
// backed by -[UIDevice identifierForVendor]. A ban keyed on that value follows
// the install, so the fix is to hand the engine a different identifier and to
// drop any locally cached copy the game kept from the previous launch.

#pragma once

namespace gw {
namespace device {

// Installs the swizzles. Safe to call once at load; re-entry is a no-op.
void Install();

// Feature gate. When false the original identifiers are returned untouched.
void SetSpoof(bool on);
bool SpoofActive();

// New identity for the next launch. The engine reads the value once during
// login, so a live rotation does not affect the session already running.
void Rotate();

// Current fake identifier (hex UUID form, no dashes).
const char* CurrentId();

} // namespace device
} // namespace gw
