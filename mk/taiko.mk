# Taiko no Tatsujin: Drum 'n' Fun! profile (make GAME=taiko ...). Included by the Makefile before the object lists are
# made. It keeps the generic host (kernel, loader, IPC, services, NVN, Vulkan backend, input, audio) and drops what only
# makes sense for Link's Awakening: the randomizer, its HLE features, the LAS-specific recolour / weather / texture
# patches and their UI. Whatever the generic code still wants from the dropped parts is stubbed in runtime/taiko/.
TAIKO_HLE := apple_trees chamber delegate_null digs doorjump dpad_items enemy_random escape flags_ext hint_sheet \
             hookshot hud_corners hud_hearts keysanity miniboss mirror pets pot_glow qol quick_pickup rescue run_timer \
             shell_spots shopsanity silent_pickups souls triforce warp widescreen
TAIKO_RT_EXCLUDE := runtime/rando.c runtime/cosmetic_colour.c runtime/cosmetics_seed.c runtime/livesplit.c \
                    runtime/menu_sfx.c runtime/nvn/texpatch.c runtime/nvn/weather.c runtime/nvn/weather_cycle.c \
                    $(wildcard runtime/nvn/recolour*.c) $(addprefix runtime/hle/,$(addsuffix .c,$(TAIKO_HLE)))
RT_SRC := $(filter-out $(TAIKO_RT_EXCLUDE),$(RT_SRC)) $(wildcard runtime/taiko/*.c)
BACKEND_SRC := $(filter-out %/weather_vk.c %/snow_vk.c %/plastic_vk.c,$(BACKEND_SRC))
BACKEND_OBJ := $(patsubst runtime/%.cpp,$(B)/rt/%.o,$(patsubst runtime/%.c,$(B)/rt/%.o,$(BACKEND_SRC))) \
               $(filter %windows_rc.o,$(BACKEND_OBJ))
UI_SRC :=
UI_OBJ := $(patsubst runtime/%.mm,$(B)/rt/%.o,$(UI_SRC))
# (-DGAME_TAIKO is added to RTFLAGS / CXXFLAGS in the Makefile, after they are defined)
# hwopus (runtime/taiko/hwopus.c) decodes with the host libopus
LDFLAGS += -lopus
