// Host-side stand-ins for the Link's Awakening parts that the Taiko profile drops (mk/taiko.mk): the randomizer and its
// HLE features, weather, recolouring, texture patches, widescreen / mirror / HUD-corner fixes, the overlay menu and the
// start screen. The generic host (renderer, input, file system, pacing) still calls into them at fixed points; each
// stand-in answers "feature off". Taiko-specific features replace these one by one as they are written.
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <vulkan/vulkan.h>

#include "cosmetic_colour.h"
#include "cpu.h"
#include "nvn/nvn.h"
#include "nvn/recolour.h"
#include "nvn/texpatch.h"
#include "nvn/weather.h"
#include "ui/menu.h"

// ---- start screen, version, randomizer, menu sounds
const char *larecomp_version(void) { return "taiko-dev"; }
void launcher_run(const char *root) {
    (void)root;
    fprintf(stderr, "[main] the Taiko build has no start screen: run with --play <folder holding exefs and romfs>\n");
    exit(3);
}
void rando_boot(void) { extern void taiko_rate_boot(void); taiko_rate_boot(); }  // (the update rate: runtime/taiko/rate.c)
const char *rando_seed_dir(void) { return NULL; }
bool rando_romfs_override(const char *path, char *out, size_t cap) { (void)path, (void)out, (void)cap; return false; }
void menu_sfx_set_game_dir(const char *dir) { (void)dir; }
void menu_sfx_load_now(void) {}
void col_parse(CosColour *c, const char *val) { (void)c, (void)val; }
void col_format(const CosColour *c, char *out, size_t n) { (void)c; if (n) out[0] = 0; }

// ---- overlay menu (replaced by a Taiko overlay later)
bool menu_handle_event(const SDL_Event *e) { (void)e; return false; }
bool menu_is_open(void) { return false; }
bool menu_input_captured(void) { return false; }
void menu_apply_window_requests(void *sdl_window) { (void)sdl_window; }
void menu_render(void *cmd, uint32_t target_w, uint32_t target_h) { (void)cmd, (void)target_w, (void)target_h; }
void menu_test_open(void) {}
int menu_keyboard_run(const char *initial, int max_len, char *out, int cap) {
    (void)initial, (void)max_len;
    if (cap > 0) out[0] = 0;
    return 0;
}
void rt_window_size(int *w, int *h) { (void)w, (void)h; }
void rt_window_remember(void *sdl_window) { (void)sdl_window; }
void warp_frame(uint64_t frame) { (void)frame; }
void save_editor_frame(uint64_t frame) { (void)frame; }

// ---- per-frame game ticks the input thread calls
void warp_game_tick(Cpu *c) { (void)c; }
void chamber_game_tick(Cpu *c, uint64_t frame) { (void)c, (void)frame; }
void digs_game_tick(Cpu *c, uint64_t frame) { (void)c, (void)frame; }
void apple_trees_tick(Cpu *c, uint64_t frame) { (void)c, (void)frame; }
void pot_bush_game_tick(Cpu *c, uint64_t frame) { (void)c, (void)frame; }
void shell_spots_tick(Cpu *c, uint64_t frame) { (void)c, (void)frame; }
void give_item_tick(Cpu *c, uint64_t frame) { (void)c, (void)frame; }
void pets_game_tick(Cpu *c) { (void)c; }
void qol_tick(void) {}
void run_timer_tick(void) {}
void run_timer_title(void) {}
void run_timer_ending_movie(void) {}
int game_in_play(void) { return 1; }
const char *game_level_name(void) { return ""; }
uint64_t game_camera_zone(void) { return 0; }
bool world_on_screen(void) { return false; }
int cheats_link_health(int *max) { (void)max; return 0; }
uint64_t dpad_items_input(uint64_t b) { return b; }
uint64_t pets_menu_input(uint64_t b, int32_t st[4]) { (void)st; return b; }
uint64_t tracker_map_input(uint64_t b, int32_t st[4]) { (void)st; return b; }
bool mirror_input(void) { return false; }
void input_note_rstick(int32_t ry) { (void)ry; }

// ---- test-script state that hle/input.c reads (LARECOMP_INPUT scripts); no scripts run in this build
int32_t g_stick_lx, g_stick_ly, g_test_lx, g_test_ly;
uint64_t g_stick_freeze_until, g_test_stick_until, g_test_buttons, g_test_buttons_until;
char g_window_shot_request[256];

// ---- file system hooks (save-file and RomFS read / write observers)
void dpad_items_save_read(const char *path, uint64_t addr, int64_t off, int64_t size) { (void)path, (void)addr, (void)off, (void)size; }
void dpad_items_save_written(const char *path, uint64_t addr, int64_t off, int64_t size) { (void)path, (void)addr, (void)off, (void)size; }
void flags_ext_save_read(const char *path, uint64_t addr, int64_t off, int64_t size) { (void)path, (void)addr, (void)off, (void)size; }
bool flags_ext_save_written(const char *path, uint64_t addr, int64_t off, int64_t size) { (void)path, (void)addr, (void)off, (void)size; return false; }
void save_editor_file_read(const char *path, uint64_t addr, int64_t off, int64_t size) { (void)path, (void)addr, (void)off, (void)size; }
void weather_cycle_save_read(const char *path, uint64_t addr, int64_t off, int64_t size) { (void)path, (void)addr, (void)off, (void)size; }
void weather_cycle_save_written(const char *path, uint64_t addr, int64_t off, int64_t size) { (void)path, (void)addr, (void)off, (void)size; }
void enemy_random_filter(const char *host, uint64_t off, uint8_t *dst, uint64_t n) { (void)host, (void)off, (void)dst, (void)n; }
void romfs_file_read_hook(const char *path) { (void)path; }

// ---- code-patch hook targets (hle/hooks.c); the Taiko build patches no instruction, so none is ever reached
int rt_actor_event(Cpu *c) { (void)c; return 0; }
int rt_crashout_skip(uint64_t o) { (void)o; return 0; }
void rt_dig_hole(Cpu *c) { (void)c; }
void rt_frame_job_finish(uint64_t job) { (void)job; }
void rt_frame_job_kickoff(uint64_t owner) { (void)owner; }
int rt_gohma_free(void) { return 0; }
uint32_t rt_gohma_heading(uint64_t gohma, uint32_t track) { (void)gohma; return track; }
uint64_t rt_hole_cap(void) { return 0; }
void rt_mb_seen(uint64_t o) { (void)o; }
void rt_owner_call_notify(Cpu *c, uint64_t obj) { (void)c, (void)obj; }
int rt_shadow_link_appear(uint64_t o) { (void)o; return 0; }
int rt_shadow_link_bgm(void) { return 0; }

// ---- renderer extras: tints, icons, texture patches, recolouring
void escape_bottle_tint(int kind, const float *ui, uint32_t ui_size, float tint[8]) { (void)kind, (void)ui, (void)ui_size, (void)tint; }
bool hint_sheet_icon_draw(const float *ui, uint32_t ui_size) { (void)ui, (void)ui_size; return false; }
bool pets_hide_item_cursor(void) { return false; }
bool pot_glow_active(void) { return false; }
void pot_gold_tint(float tint[8]) { (void)tint; }
bool pot_instance_gold(const float *m) { (void)m; return false; }
bool pot_level_active(void) { return false; }
bool pot_tint(const float *m, float tint[8], uint64_t mesh) { (void)m, (void)tint, (void)mesh; return false; }
void recolour_add(int cls[2], int c) { (void)cls, (void)c; }
int recolour_class_of(int id) { (void)id; return 0; }
void recolour_tint_draw(const int cls[2], float tint[RECOLOUR_TINT_FLOATS]) { (void)cls, (void)tint; }
int texpatch_identify(const NvnTexture *t) { (void)t; return -1; }
uint32_t texpatch_generation(void) { return 0; }
void texpatch_apply(int id, uint32_t lv, uint8_t *blocks, uint32_t w, uint32_t h, uint32_t row) {
    (void)id, (void)lv, (void)blocks, (void)w, (void)h, (void)row;
}
int texpatch_bottle_kind(int id) { (void)id; return 0; }
int texpatch_heart_kind(int id) { (void)id; return 0; }
void texpatch_heart_tint(int kind, float tint[8]) { (void)kind, (void)tint; }
NvnTexture *texpatch_hint_icon(void) { return NULL; }
bool texpatch_is_item_cursor(int id) { (void)id; return false; }

// ---- weather
bool vk_weather_probes(float out[WEATHER_PROBES]) { (void)out; return false; }
void vk_weather_pass(VkImageView color, VkFormat fmt, uint32_t w, uint32_t h, VkImageView depth, const WeatherFrame *wf,
                     int parts, bool dbg) {
    (void)color, (void)fmt, (void)w, (void)h, (void)depth, (void)wf, (void)parts, (void)dbg;
}
bool vk_snow_pass(VkImage color_img, VkImageView color, VkFormat fmt, uint32_t cw, uint32_t ch, VkImageView depth,
                  VkImageView stencil, SnowFrame *sf) {
    (void)color_img, (void)color, (void)fmt, (void)cw, (void)ch, (void)depth, (void)stencil, (void)sf;
    return false;
}
bool weather_frame(WeatherFrame *f, uint64_t frame, const float probe[WEATHER_PROBES]) { (void)f, (void)frame, (void)probe; return false; }
void weather_scene_camera(const float *u, uint64_t size, uint64_t frame) { (void)u, (void)size, (void)frame; }
void weather_scene_vp(const float *vp, uint64_t frame) { (void)vp, (void)frame; }
void weather_cycle_scene(void) {}
bool weather_snow_on(void) { return false; }
bool weather_snow_animated(uint64_t key, const void *vtx, uint64_t size, uint64_t frame) { (void)key, (void)vtx, (void)size, (void)frame; return false; }
bool weather_snow_cover(SnowFrame *s, const float vp[16]) { (void)s, (void)vp; return false; }
int weather_snow_tree(const float pos[3]) { (void)pos; return 0; }

// ---- widescreen, mirror mode, HUD corners (the Taiko window letterboxes the game's own 16:9 image)
bool widescreen_allowed(void) { return false; }
void widescreen_backdrop_seen(uint64_t hash) { (void)hash; }
float widescreen_effect_stretch(uint64_t fs_hash) { (void)fs_hash; return 1.0f; }
void widescreen_frame_end(uint64_t frame) { (void)frame; }
// The whole game image, in the whole window (the viewport arguments are left as the caller set them). The caller reads
// crop (uv origin and size) unconditionally: it must be written.
void widescreen_present_crop(uint64_t frame, double shape, float crop[4], double *vx, double *vy, double *vw, double *vh) {
    (void)frame, (void)shape, (void)vx, (void)vy, (void)vw, (void)vh;
    crop[0] = crop[1] = 0, crop[2] = crop[3] = 1;
}
void widescreen_scene_ubo(const float *u, uint64_t size) { (void)u, (void)size; }
void widescreen_set_factor(float f) { (void)f; }
bool widescreen_ui_pane_partial(const float *u, uint64_t size) { (void)u, (void)size; return false; }
bool mirror_draw(bool composite) { (void)composite; return false; }
bool mirror_scene_size(uint32_t sw, uint32_t sh, uint32_t w, uint32_t h) { (void)sw, (void)sh, (void)w, (void)h; return false; }
void scene_size_log(bool composite, uint32_t sw, uint32_t sh, uint32_t w, uint32_t h) { (void)composite, (void)sw, (void)sh, (void)w, (void)h; }
bool hud_corners_active(void) { return false; }
bool hud_corners_bars(uint64_t frame, int w, int h, int bar[4]) { (void)frame, (void)w, (void)h, (void)bar; return false; }
const void *hud_corners_ubo(const float *u, uint64_t size, float k, float ky) { (void)u, (void)size, (void)k, (void)ky; return NULL; }
