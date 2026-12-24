// Used by host-check.sh, in CI on Linux; the DevEco build uses the SDK header.
// Host-check shim: HarmonyOS's "napi/native_api.h" is Node-API, so Node.js's header stands in for it on this computer.
#include <node_api.h>
