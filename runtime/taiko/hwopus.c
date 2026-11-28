// hwopus: nn::codec's hardware Opus decoder (IHardwareOpusDecoderManager / IHardwareOpusDecoder), on the host's libopus.
// Taiko streams its songs and voices through it; with only a logging stub the song never decodes and the loading
// screen of a song never ends.
// Layout of the commands from the public service documentation (Switchbrew "Audio services"); the approach (a libopus
// decoder per session, Opus packets behind Nintendo's 8-byte big-endian header: u32 packet size, u32 final range)
// follows MacNativeGames' MIT hwopus.c.
#include <opus/opus.h>
#include <opus/opus_multistream.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../hle.h"
#include "../ipc.h"

typedef struct {
    OpusDecoder *dec;
    OpusMSDecoder *ms;
    int rate, channels;
} HwOpus;

static void hwopus_close(Service *s) {
    HwOpus *d = s->state;
    if (!d) return;
    if (d->dec) opus_decoder_destroy(d->dec);
    if (d->ms) opus_multistream_decoder_destroy(d->ms);
    free(d);
    s->state = NULL;
}

static uint32_t be32(const uint8_t *p) { return (uint32_t)p[0] << 24 | (uint32_t)p[1] << 16 | (uint32_t)p[2] << 8 | p[3]; }

// IHardwareOpusDecoder. 0 / 2: DecodeInterleaved[ForMultiStream]Old (in: buffer 5, out: buffer 6; returns u32 consumed,
// u32 samples); 4 / 5: ...WithPerfOld, 6 / 7: ...WithPerfAndResetOld and 8 / 9: DecodeInterleaved[ForMultiStream] (SDK 7+),
// all of them returning u32 consumed, u32 samples, u64 time; 6 to 9 take a u8 reset flag; 1 / 3: SetContext (unused).
static void hwopus_decoder(Service *s, IpcReq *req, IpcResp *resp) {
    HwOpus *d = s->state;
    switch (req->cmd) {
    case 1: case 3: return;
    case 0: case 2: case 4: case 5: case 6: case 7: case 8: case 9: break;
    default:
        LOG("[hwopus] decoder: unknown command %u\n", req->cmd);
        return;
    }
    bool with_perf = req->cmd >= 4;
    if (req->cmd >= 6 && req->data_size >= 1 && IN(uint8_t, 0) && d) {
        if (d->dec) opus_decoder_ctl(d->dec, OPUS_RESET_STATE);
        if (d->ms) opus_multistream_decoder_ctl(d->ms, OPUS_RESET_STATE);
    }
    IpcBuf *in = in_buf(req, 0), *out = out_buf(req, 0);
    int samples = 0;
    uint32_t consumed = 0;
    if (d && in && out && in->addr && out->addr && in->size >= 8 && out->size) {
        const uint8_t *pkt = (const uint8_t *)(uintptr_t)in->addr;
        uint32_t n = be32(pkt);
        if (n <= in->size - 8) {
            int cap = (int)(out->size / (sizeof(int16_t) * (size_t)d->channels));
            if (cap > 5760) cap = 5760;  // (120 ms at 48 kHz: the longest Opus frame)
            int16_t *pcm = (int16_t *)(uintptr_t)out->addr;
            int got = d->ms ? opus_multistream_decode(d->ms, pkt + 8, (opus_int32)n, pcm, cap, 0)
                            : opus_decode(d->dec, pkt + 8, (opus_int32)n, pcm, cap, 0);
            if (got >= 0) { samples = got; consumed = 8 + n; }
            else {
                static int nlog;
                if (nlog++ < 10) LOG("[hwopus] decode failed: %s\n", opus_strerror(got));
                consumed = 8 + n;  // (skip the packet: the stream goes on)
            }
        }
    }
    static unsigned long ncalls, nsilent;
    ncalls++;
    if (!samples) nsilent++;
    if (ncalls == 1 || ncalls % 2000 == 0) LOG("[hwopus] %lu decode calls so far (%lu produced nothing), last: %d samples\n", ncalls, nsilent, samples);
    OUT(int32_t, 0) = (int32_t)consumed;
    OUT(int32_t, 4) = samples;
    if (with_perf) { OUT(uint64_t, 8) = 0; resp_size(resp, 16); }
    else resp_size(resp, 8);
}

static Service *open_decoder(int rate, int channels, int streams, int coupled, const uint8_t *mapping) {
    HwOpus *d = calloc(1, sizeof *d);
    if (!d) return NULL;
    d->rate = rate, d->channels = channels;
    int err = 0;
    if (streams > 0) d->ms = opus_multistream_decoder_create(rate, channels, streams, coupled, mapping, &err);
    else d->dec = opus_decoder_create(rate, channels, &err);
    if (err != OPUS_OK || (!d->ms && !d->dec)) {
        LOG("[hwopus] cannot open a decoder (%d Hz, %d channels, %d streams): %s\n", rate, channels, streams, opus_strerror(err));
        free(d);
        return NULL;
    }
    Service *svc = service_new("IHardwareOpusDecoder", hwopus_decoder, d);
    svc->on_close = hwopus_close;
    return svc;
}

// IHardwareOpusDecoderManager. 0: OpenHardwareOpusDecoder(s32 rate, s32 channels, u32 work buffer size, work buffer
// transfer memory); 1: GetWorkBufferSize(s32 rate, s32 channels); 2 / 3: the same for multi-stream, with the 0x110 bytes
// MultiStreamParameters (rate, channels, streams, coupled streams, channel mapping) in a buffer.
SERVICE("hwopus", hwopus) {
    (void)s;
    switch (req->cmd) {
    case 0: {
        Service *dec = open_decoder(IN(int32_t, 0), IN(int32_t, 4), 0, 0, NULL);
        if (!dec) { resp->result = 0x1A0C; break; }
        ipc_return_object(resp, dec);
        {
            extern int kernel_region_count(void);
            extern void kernel_log_regions(void);
            static int nopen; if (nopen++ % 30 == 0) kernel_log_regions();
            LOG("[hwopus] decoder opened: %d Hz, %d channels (kernel regions %d)\n", IN(int32_t, 0), IN(int32_t, 4), kernel_region_count());
            { extern void breadcrumb(const char *fmt, ...); breadcrumb("sound decoder opened (%d ch)", IN(int32_t, 4)); }
            // (research, LARECOMP_SOUND_CHAIN=1) who asked: the guest call chain, to find the code behind a sound's timing
            if (getenv("LARECOMP_SOUND_CHAIN") && kernel_current_cpu()) {
                Cpu *cpu = kernel_current_cpu();
                char chain[900];
                int len = snprintf(chain, sizeof chain, "lr %llx", (unsigned long long)cpu->x[30]);
                uint64_t fp = cpu->x[29];
                for (int n = 0; n < 32 && fp >= GUEST_LO && fp + 16 <= GUEST_HI && !(fp & 7) && len < (int)sizeof chain - 24; n++) {
                    uint64_t ret = ((uint64_t *)(uintptr_t)fp)[1], next = ((uint64_t *)(uintptr_t)fp)[0];
                    len += snprintf(chain + len, sizeof chain - (size_t)len, " <- %llx", (unsigned long long)ret);
                    if (next <= fp) break;
                    fp = next;
                }
                LOG("[sound] chain: %s\n", chain);
            }
        }
        break;
    }
    case 1: {
        int ch = IN(int32_t, 4);
        OUT(uint32_t, 0) = (uint32_t)opus_decoder_get_size(ch < 1 ? 1 : ch) + 0x1000;
        resp_size(resp, 4);
        break;
    }
    case 2: case 3: {
        IpcBuf *b = in_buf(req, 0);
        if (!b || !b->addr || b->size < 0x10) { resp->result = 0x1A0C; break; }
        const uint8_t *p = (const uint8_t *)(uintptr_t)b->addr;
        int32_t rate, ch, streams, coupled;
        memcpy(&rate, p, 4), memcpy(&ch, p + 4, 4), memcpy(&streams, p + 8, 4), memcpy(&coupled, p + 12, 4);
        if (req->cmd == 3) {
            OUT(uint32_t, 0) = (uint32_t)opus_multistream_decoder_get_size(streams < 1 ? 1 : streams, coupled < 0 ? 0 : coupled) + 0x1000;
            resp_size(resp, 4);
            break;
        }
        Service *dec = open_decoder(rate, ch, streams < 1 ? 1 : streams, coupled, p + 0x10);
        if (!dec) { resp->result = 0x1A0C; break; }
        ipc_return_object(resp, dec);
        LOG("[hwopus] multi-stream decoder opened: %d Hz, %d channels, %d streams\n", rate, ch, streams);
        break;
    }
    default:
        LOG("[hwopus] unknown command %u\n", req->cmd);
        break;
    }
}
