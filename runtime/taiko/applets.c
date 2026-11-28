// System applets the game can open and this runtime has no screen for. Without these the game waited for the applet's end for ever: pressing + or -
// on the mode select ("Go to Nintendo eShop", also its last menu entry) froze the game (the main thread in nn::applet::CreateLibraryApplet under
// nn::ec::ShowShopAddOnContentList, called from the mode scene at 0x70002a2d18). Each returns at once, as if the player had closed the screen.
#include "../hle.h"
#include "../rt.h"

HLE_FUNC("_ZN2nn2ec24ShowShopAddOnContentListENS_13ApplicationIdE", hle_show_shop) {
    LOG("[applet] the Nintendo eShop is not available: closed at once\n");
    c->x[0] = 0;
}

// nn::err::ShowError: the system's error screen (three overloads). The code goes to the log instead.
HLE_FUNC("_ZN2nn3err9ShowErrorENS_6ResultE", hle_show_error_result) {
    LOG("[applet] error screen (result 0x%x): closed at once\n", (unsigned)c->x[0]);
}
HLE_FUNC("_ZN2nn3err9ShowErrorENS0_9ErrorCodeE", hle_show_error_code) {
    LOG("[applet] error screen (error code %u-%u): closed at once\n", (unsigned)c->x[0], (unsigned)(c->x[0] >> 32));
}
HLE_FUNC("_ZN2nn3err9ShowErrorERKNS0_18ErrorResultVariantE", hle_show_error_variant) {
    (void)c;
    LOG("[applet] error screen (variant): closed at once\n");
}
