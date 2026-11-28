// The game's online mode (Online Battle) needs Nintendo's network, which this port does not have: the console's network library (nn::nifm) is
// answered with "no network", so the game shows its own message and goes back, instead of the SDK dereferencing the connection it never got
// (choosing Online Battle crashed: c0000005 under nn::nifm::SetLocalNetworkMode).
#include "../hle.h"
#include "../rt.h"

#define R_NO_NETWORK ((uint64_t)(110 | (300u << 9)))  // (nifm module 110: any failure; the game only checks success)

HLE_FUNC("_ZN2nn4nifm10InitializeEv", hle_nifm_initialize) { c->x[0] = 0; }
HLE_FUNC("_ZN2nn4nifm19SetLocalNetworkModeEb", hle_nifm_local_mode) { (void)c; }
HLE_FUNC("_ZN2nn4nifm20SubmitNetworkRequestEv", hle_nifm_submit) { (void)c; LOG("[net] network requested: there is none\n"); }
HLE_FUNC("_ZN2nn4nifm22IsNetworkRequestOnHoldEv", hle_nifm_on_hold) { c->x[0] = 0; }
HLE_FUNC("_ZN2nn4nifm18IsNetworkAvailableEv", hle_nifm_available) { c->x[0] = 0; }
HLE_FUNC("_ZN2nn4nifm31HandleNetworkRequestErrorResultEv", hle_nifm_error) { c->x[0] = R_NO_NETWORK; }
HLE_FUNC("_ZN2nn4nifm26GetCurrentPrimaryIpAddressEP7in_addr", hle_nifm_ip) { c->x[0] = R_NO_NETWORK; }
HLE_FUNC("_ZN2nn4nifm22GetCurrentIpConfigInfoEP7in_addrS2_S2_S2_S2_", hle_nifm_ip_config) { c->x[0] = R_NO_NETWORK; }
HLE_FUNC("_ZN2nn4nifm22GetCurrentProxySettingEPNS0_12ProxySettingE", hle_nifm_proxy) { c->x[0] = R_NO_NETWORK; }

// Local wireless (Local Wireless Session) needs the console's radio, and nn::ldn crashed inside the SDK with no ldn service behind it. It is
// answered as a console with nobody around: the library starts, making or joining a room fails (the game shows its own error and goes back) and a
// search finds no room. Answering Initialize itself with a failure left the game on a black screen for ever.
#define R_NO_WIRELESS ((uint64_t)(203 | (32u << 9)))  // (ldn module 203)

// The game waits on the library's state-change event when it leaves a room (nn::os::WaitSystemEvent aborted on the event nobody had created), so
// AttachStateChangeEvent makes a real one (auto-clear) with the SDK's own functions and every call that would change the state signals it.
static uint64_t g_state_event;

static void state_changed(Cpu *c) {
    if (!g_state_event) return;
    c->x[0] = g_state_event;
    guest_call(c, guest_sym("_ZN2nn2os17SignalSystemEventEPNS0_15SystemEventTypeE"));
}

HLE_FUNC("_ZN2nn3ldn22AttachStateChangeEventEPNS_2os15SystemEventTypeE", hle_ldn_attach) {
    g_state_event = c->x[0];
    c->x[1] = 1;  // EventClearMode_AutoClear
    c->x[2] = 0;  // not shared with another process
    guest_call(c, guest_sym("_ZN2nn2os17CreateSystemEventEPNS0_15SystemEventTypeENS0_14EventClearModeEb"));
    c->x[0] = 0;
}

#define LDN_QUIET(sym, fn) HLE_FUNC(sym, fn) { c->x[0] = 0; }
#define LDN_OK(sym, fn) HLE_FUNC(sym, fn) { state_changed(c); c->x[0] = 0; }
#define LDN_FAIL(sym, fn) HLE_FUNC(sym, fn) { state_changed(c); c->x[0] = R_NO_WIRELESS; }
LDN_OK("_ZN2nn3ldn10InitializeEv", hle_ldn_initialize)
LDN_OK("_ZN2nn3ldn8FinalizeEv", hle_ldn_finalize)
LDN_OK("_ZN2nn3ldn11OpenStationEv", hle_ldn_open_station)
LDN_OK("_ZN2nn3ldn12CloseStationEv", hle_ldn_close_station)
LDN_OK("_ZN2nn3ldn15OpenAccessPointEv", hle_ldn_open_ap)
LDN_OK("_ZN2nn3ldn16CloseAccessPointEv", hle_ldn_close_ap)
LDN_OK("_ZN2nn3ldn14DestroyNetworkEv", hle_ldn_destroy)
LDN_OK("_ZN2nn3ldn10DisconnectEv", hle_ldn_disconnect)
LDN_QUIET("_ZN2nn3ldn8GetStateEv", hle_ldn_state)
LDN_QUIET("_ZN2nn3ldn19GetDisconnectReasonEv", hle_ldn_reason)
LDN_QUIET("_ZN2nn3ldn22SetStationAcceptPolicyENS0_12AcceptPolicyE", hle_ldn_policy)
LDN_FAIL("_ZN2nn3ldn13CreateNetworkERKNS0_13NetworkConfigERKNS0_14SecurityConfigERKNS0_10UserConfigE", hle_ldn_create)
LDN_FAIL("_ZN2nn3ldn20CreateNetworkPrivateERKNS0_13NetworkConfigERKNS0_14SecurityConfigERKNS0_17SecurityParameterERKNS0_10UserConfigEiPKNS0_12AddressEntryE", hle_ldn_create_private)
LDN_FAIL("_ZN2nn3ldn7ConnectERKNS0_11NetworkInfoERKNS0_14SecurityConfigERKNS0_10UserConfigEiNS0_13ConnectOptionE", hle_ldn_connect)
LDN_FAIL("_ZN2nn3ldn14ConnectPrivateERKNS0_13NetworkConfigERKNS0_14SecurityConfigERKNS0_17SecurityParameterERKNS0_10UserConfigEiNS0_13ConnectOptionE", hle_ldn_connect_private)
HLE_FUNC("_ZN2nn3ldn14GetNetworkInfoEPNS0_11NetworkInfoE", hle_ldn_info) { c->x[0] = R_NO_WIRELESS; }
HLE_FUNC("_ZN2nn3ldn14GetNetworkInfoEPNS0_11NetworkInfoEPNS0_16NodeLatestUpdateEi", hle_ldn_info_nodes) { c->x[0] = R_NO_WIRELESS; }
HLE_FUNC("_ZN2nn3ldn16SetAdvertiseDataEPKvm", hle_ldn_advert) { c->x[0] = R_NO_WIRELESS; }
HLE_FUNC("_ZN2nn3ldn14GetIpv4AddressEPNS0_11Ipv4AddressEPNS0_10SubnetMaskE", hle_ldn_ip) { c->x[0] = R_NO_WIRELESS; }
HLE_FUNC("_ZN2nn3ldn16GetNetworkConfigEPNS0_13NetworkConfigE", hle_ldn_config) { c->x[0] = R_NO_WIRELESS; }
HLE_FUNC("_ZN2nn3ldn20GetSecurityParameterEPNS0_17SecurityParameterE", hle_ldn_security) { c->x[0] = R_NO_WIRELESS; }
HLE_FUNC("_ZN2nn3ldn4ScanEPNS0_11NetworkInfoEPiiRKNS0_10ScanFilterEi", hle_ldn_scan) { if (c->x[1]) *(int32_t *)(uintptr_t)c->x[1] = 0; c->x[0] = 0; }  // no rooms
HLE_FUNC("_ZN2nn3ldn11ScanPrivateEPNS0_11NetworkInfoEPiiRKNS0_10ScanFilterEi", hle_ldn_scan_private) { if (c->x[1]) *(int32_t *)(uintptr_t)c->x[1] = 0; c->x[0] = 0; }  // no rooms
