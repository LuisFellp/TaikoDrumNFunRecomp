// Exclusive full screen on Windows (VK_EXT_full_screen_exclusive, application controlled), an option for players who want the
// image to reach the display without the compositor (DWM): no composition, so VRR (FreeSync / G-Sync) follows the presents
// and the extra frame of composition latency is gone. Off unless fullscreen_exclusive = 1 in larecomp.ini (or
// LARECOMP_VK_FSE=1) and the window is full screen. The borderless full screen window can already get Independent Flip
// from Windows; this is for when it does not. Kept apart from device.c because it needs <windows.h> and the win32 half of
// Vulkan, which the rest of the backend does not include.
//
// Its own file, its own includes: device.c asks it for the extension names, the swapchain's pNext chain, and to acquire /
// release the exclusive mode after the swapchain exists.
#ifdef _WIN32
#define VK_USE_PLATFORM_WIN32_KHR
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <vulkan/vulkan.h>
#include <vulkan/vulkan_win32.h>

#include <SDL3/SDL.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>

#include "../../rt.h"
#include "../../settings.h"

bool vk_fse_wanted(void) {
    const char *e = getenv("LARECOMP_VK_FSE");
    return e ? atoi(e) != 0 : g_settings.fullscreen_exclusive;
}

const char *vk_fse_instance_ext(void) { return VK_KHR_GET_SURFACE_CAPABILITIES_2_EXTENSION_NAME; }
const char *vk_fse_device_ext(void) { return VK_EXT_FULL_SCREEN_EXCLUSIVE_EXTENSION_NAME; }

static VkSurfaceFullScreenExclusiveInfoEXT s_info;
static VkSurfaceFullScreenExclusiveWin32InfoEXT s_win32;
static bool s_acquired;

// The pNext chain for vkCreateSwapchainKHR: the exclusive mode is the application's to take (acquire), on the monitor the
// window is on.
void *vk_fse_chain(SDL_Window *window) {
    HWND hwnd = (HWND)SDL_GetPointerProperty(SDL_GetWindowProperties(window), SDL_PROP_WINDOW_WIN32_HWND_POINTER, NULL);
    if (!hwnd) return NULL;
    s_win32 = (VkSurfaceFullScreenExclusiveWin32InfoEXT){.sType = VK_STRUCTURE_TYPE_SURFACE_FULL_SCREEN_EXCLUSIVE_WIN32_INFO_EXT,
                                                         .hmonitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST)};
    s_info = (VkSurfaceFullScreenExclusiveInfoEXT){.sType = VK_STRUCTURE_TYPE_SURFACE_FULL_SCREEN_EXCLUSIVE_INFO_EXT,
                                                   .pNext = &s_win32,
                                                   .fullScreenExclusive = VK_FULL_SCREEN_EXCLUSIVE_APPLICATION_CONTROLLED_EXT};
    return &s_info;
}

void vk_fse_acquire(VkDevice dev, VkSwapchainKHR sc) {
    PFN_vkAcquireFullScreenExclusiveModeEXT acquire = (PFN_vkAcquireFullScreenExclusiveModeEXT)vkGetDeviceProcAddr(dev, "vkAcquireFullScreenExclusiveModeEXT");
    if (!acquire) { LOG("[vk] full screen exclusive: no vkAcquireFullScreenExclusiveModeEXT\n"); return; }
    VkResult r = acquire(dev, sc);
    s_acquired = r == VK_SUCCESS;
    LOG("[vk] full screen exclusive: %s (%d)\n", s_acquired ? "acquired" : "not acquired, the swapchain stays in its normal mode", (int)r);
}

void vk_fse_release(VkDevice dev, VkSwapchainKHR sc) {
    if (!s_acquired) return;
    PFN_vkReleaseFullScreenExclusiveModeEXT release = (PFN_vkReleaseFullScreenExclusiveModeEXT)vkGetDeviceProcAddr(dev, "vkReleaseFullScreenExclusiveModeEXT");
    if (release) release(dev, sc);
    s_acquired = false;
}
#endif
