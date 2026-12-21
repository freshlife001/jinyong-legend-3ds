#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <3ds.h>
#include "sound.h"
#include "WavLib.h"
#include "diagnostics.h"

enum { FirstEffect = 8, Music = 15, EffectCount = Music - FirstEffect };
typedef enum { AudioOff, AudioCsnd, AudioNdsp } AudioBackend;
static AudioBackend backend;
static bool suspended;
static FSOUND_SAMPLE SFX[NUMSFX];
static int SFXMasterVolume = MIX_MAX_VOLUME;
static int MasterVolume = MIX_MAX_VOLUME;
static int nextEffect;
static Mix_Music *lastPlayed;
static bool musicPaused;

// NDSP retains both the descriptor and the PCM pointer until the queue is cleared.
static ndspWaveBuf waves[Music + 1];
static const FSOUND_SAMPLE *playing[Music + 1];

static void audioError(const char *action, Result rc)
{
    char message[96];
    snprintf(message, sizeof(message), "%s failed (0x%08lX)", action, (unsigned long)(u32)rc);
    diagnosticsLog("AUDIO", message);
}

static bool citraHleReady(void)
{
    // Citra HLE reports register 0 ready even before loading a DSP program.
    // LLE needs a real component and must never receive the HLE placeholder.
    if (R_FAILED(dspInit())) return false;
    bool ready = false;
    Result rc = DSP_RecvDataIsReady(0, &ready);
    dspExit();
    return R_SUCCEEDED(rc) && ready;
}

static bool startNdsp(void)
{
    Result rc = ndspInit();
    if (R_FAILED(rc) && R_DESCRIPTION(rc) == RD_NOT_FOUND && citraHleReady()) {
        // Citra HLE implements the mixer itself. libctru still needs a non-null
        // component to start its mixer thread on an empty virtual SD card.
        static const u32 hleComponent = 0;
        ndspUseComponent(&hleComponent, sizeof(hleComponent), 0xFF, 0xFF);
        rc = ndspInit();
    }
    if (R_FAILED(rc)) {
        audioError("Citra ndspInit", rc);
        return false;
    }
    ndspSetOutputMode(NDSP_OUTPUT_STEREO);
    backend = AudioNdsp;
    diagnosticsLog("AUDIO", "Citra NDSP");
    return true;
}

static void startCsnd(void)
{
    Result rc = csndInit();
    if (R_FAILED(rc)) {
        audioError("csndInit", rc);
        return;
    }
    backend = AudioCsnd;
    diagnosticsLog("AUDIO", "CSND");
}

static bool isCitra(void)
{
    s64 id = 0;
    if (R_FAILED(svcGetSystemInfo(&id, 0x20000, 0))) return false;
    if (id != 0) return id == 1; // Citra = 1, Azahar = 2.

    // Citra 2018 predates emulator IDs. Require both its stubbed kernel
    // memory counter and its virtual SD layout, never just an unknown ID.
    s64 pages = -1;
    struct stat st;
    static const char virtualSd[] = "sdmc:/Nintendo 3DS/00000000000000000000000000000000/"
                                    "00000000000000000000000000000000";
    return R_SUCCEEDED(svcGetSystemInfo(&pages, 2, 0)) && pages == 0 &&
           stat(virtualSd, &st) == 0 && S_ISDIR(st.st_mode);
}

void soundInit(void)
{
    if (isCitra() && startNdsp()) return;
    startCsnd();
}

static void stopChannel(int ch)
{
    if (!playing[ch]) return;
    if (backend == AudioNdsp) {
        ndspChnWaveBufClear(ch);
        waves[ch] = (ndspWaveBuf){0};
    } else if (backend == AudioCsnd) {
        CSND_SetPlayState(ch, 0);
        csndExecCmds(true);
    }
    playing[ch] = NULL;
}

static int playChannel(int ch, FSOUND_SAMPLE *s, bool loop, int volume)
{
    if (backend == AudioOff || suspended || !s || !s->used || !s->data || !volume)
        return -1;

    float gain = (float)volume / MIX_MAX_VOLUME;
    if (backend == AudioCsnd) {
        u32 flags = s->format | (loop ? SOUND_REPEAT : 0);
        if (R_FAILED(csndPlaySound(ch, flags, s->sampleRate, gain, 0.0f,
                                   s->data, s->data, s->size))) return -1;
        playing[ch] = s;
        return 0;
    }

    bool pcm16 = s->format == SOUND_FORMAT_16BIT;
    // Match CSND's centre pan and leave headroom for simultaneous effects.
    float mix[12] = {gain * 0.5f, gain * 0.5f};
    stopChannel(ch);
    ndspChnSetFormat(ch, pcm16 ? NDSP_FORMAT_MONO_PCM16 : NDSP_FORMAT_MONO_PCM8);
    ndspChnSetRate(ch, s->sampleRate);
    ndspChnSetMix(ch, mix);
    ndspChnSetPaused(ch, false);
    waves[ch] = (ndspWaveBuf){
        .data_vaddr = s->data,
        .nsamples = pcm16 ? s->size / 2 : s->size,
        .looping = loop,
    };
    ndspChnWaveBufAdd(ch, &waves[ch]);
    playing[ch] = s;
    return 0;
}

void soundSuspend(void)
{
    if (suspended || backend == AudioOff) return;
    suspended = true;
    if (backend == AudioNdsp) {
        // libctru owns the DSP sleep hook and restores the queued buffers.
        for (int ch = FirstEffect; ch <= Music; ++ch)
            ndspChnSetPaused(ch, true);
        return;
    }
    for (int ch = FirstEffect; ch <= Music; ++ch)
        CSND_SetPlayState(ch, 0);
    csndExecCmds(true);
    csndExit();
    memset(playing, 0, sizeof(playing));
    backend = AudioOff;
}

void soundResume(void)
{
    if (!suspended) return;
    if (backend == AudioNdsp) {
        for (int ch = FirstEffect; ch <= Music; ++ch)
            ndspChnSetPaused(ch, ch == Music && musicPaused);
        suspended = false;
        return;
    }
    startCsnd();
    if (backend == AudioOff) return;
    suspended = false;
    if (lastPlayed && !musicPaused)
        Mix_PlayMusic(lastPlayed, lastPlayed->loop);
}

void soundClose(void)
{
    Mix_HaltMusic();
    for (int i = 0; i < NUMSFX; ++i)
        FSOUND_Sample_Free(&SFX[i]);
    if (backend == AudioNdsp) ndspExit();
    if (backend == AudioCsnd) csndExit();
    backend = AudioOff;
    suspended = false;
}

FILE* openFile(const char* fn, const char* mode)
{
	if(!fn || !mode)return NULL;
	return fopen(fn, mode);
}

static bool loadSFX(FSOUND_SAMPLE *sample, const char *filename)
{
	WAVInfo_t wave = WAV_Open(filename);
	if (!wave) return false;

	int channels = WAV_Channels(wave);
	int bits = WAV_BitsPerSample(wave);
	long sampleRate = WAV_SampleFreq(wave);
	if (channels <= 0 || (bits != 8 && bits != 16) || sampleRate <= 0) {
		WAV_Free(wave);
		return false;
	}

	long sampleCount;
	u8 *data = WAV_TakeData(wave, &sampleCount);
	WAV_Free(wave);
	if (!data) return false;
	if (sampleCount < channels || sampleCount % channels != 0) {
		free(data);
		return false;
	}

	// WAV_TakeData counts interleaved samples. Keep one sample per frame.
	size_t frames = sampleCount / channels;
	size_t bytesPerSample = bits / 8;
	u32 size = frames * bytesPerSample;
	u8 *mono = linearMemAlign(size, 0x80);
	if (!mono) {
		free(data);
		return false;
	}

	if (channels == 1) {
		memcpy(mono, data, size);
	} else if (bits == 8) {
		for (size_t frame = 0; frame < frames; frame++)
			mono[frame] = data[frame * channels];
	} else {
		u16 *output = (u16 *)mono;
		const u16 *input = (const u16 *)data;
		for (size_t frame = 0; frame < frames; frame++)
			output[frame] = input[frame * channels];
	}
	free(data);

    if (backend == AudioNdsp) {
        Result rc = DSP_FlushDataCache(mono, size);
        if (R_FAILED(rc)) {
            audioError("DSP_FlushDataCache", rc);
            linearFree(mono);
            return false;
        }
    }

	*sample = (FSOUND_SAMPLE){
		.data = mono,
		.size = size,
		.format = bits == 8 ? SOUND_FORMAT_8BIT : SOUND_FORMAT_16BIT,
		.sampleRate = sampleRate,
		.used = true,
	};
	return true;
}

int FSOUND_Init(u32 freq, u32 bps, u32 unkn)
{
	return backend != AudioOff;
}

int FSOUND_GetSFXMasterVolume()
{
	return SFXMasterVolume;
}

int FMUSIC_GetMasterVolume(FMUSIC_MODULE* s)
{
	return MasterVolume;
}

void FMUSIC_SetMasterVolume(FMUSIC_MODULE* s, u8 volume)
{
	MasterVolume = volume;
}

void FSOUND_SetSFXMasterVolume(u8 volson)
{
	SFXMasterVolume = volson;
}

void FSOUND_PlaySound(int chl, FSOUND_SAMPLE *s)
{
    nextEffect = (nextEffect + 1) % EffectCount;
    playChannel(FirstEffect + nextEffect, s, false, SFXMasterVolume);
}

void FMUSIC_StopSong(FMUSIC_MODULE *s)
{
    Mix_HaltMusic();
}

void FMUSIC_PlaySong(FMUSIC_MODULE *s)
{
    if (s) Mix_PlayMusic(s, s->loop);
}

FSOUND_SAMPLE* FSOUND_Sample_Load(int flag, const char * f,int a, int b, int c)
{
	int i;
	for(i=0;i<NUMSFX;i++)
	{
		if(!SFX[i].used)
		{
			return loadSFX(&SFX[i], f) ? &SFX[i] : NULL;
		}
	}
	return NULL;
}

FMUSIC_MODULE* FMUSIC_LoadSong(const char *f)
{
    return FSOUND_Sample_Load(0, f, 0, 0, 0);
}

void FSOUND_Close()
{
	return;
}

void Mix_CloseAudio()
{
	return;
}


void FMUSIC_SetLooping(FMUSIC_MODULE* s, bool flag)
{
	if (s)
		s->loop=flag;
}

void FSOUND_Sample_Free(FSOUND_SAMPLE *s)
{
    if (!s || !s->used) return;
    if (lastPlayed == s) Mix_HaltMusic();
    // The game recycles effect slots while an earlier sound may still be playing.
    for (int ch = FirstEffect; ch <= Music; ++ch)
        if (playing[ch] == s) stopChannel(ch);
    linearFree(s->data);
    *s = (FSOUND_SAMPLE){0};
}

void FMUSIC_FreeSong(FMUSIC_MODULE *s)
{
    FSOUND_Sample_Free(s);
}

void Mix_FreeChunk(Mix_Chunk *s)
{
    FSOUND_Sample_Free(s);
}

void Mix_FreeMusic(Mix_Music *s)
{
    FSOUND_Sample_Free(s);
}

int Mix_PlayChannel(int requested, Mix_Chunk *s, int loops)
{
    int effect = requested < 0 ? 0 : (requested + 1) % EffectCount;
    return playChannel(FirstEffect + effect, s, loops != 0, SFXMasterVolume);
}

int Mix_PlayMusic(Mix_Music *s, int loops)
{
    if (playChannel(Music, s, loops != 0, MasterVolume) < 0) return -1;
    lastPlayed = s;
    s->loop = loops != 0;
    musicPaused = false;
    return 0;
}

int Mix_PlayingMusic(void)
{
    return lastPlayed != NULL;
}

int Mix_OpenAudio( int audio_rate, u16 audio_format, int audio_channels, int bufsize ){
	return FSOUND_Init(audio_rate, 0, 0) ? 0 : -1;
}

void Mix_VolumeMusic( int volume ){
	MasterVolume = volume;
}

void Mix_VolumeChunk(Mix_Chunk *chunk, int volume){
	SFXMasterVolume = volume;
}

Mix_Chunk * Mix_LoadWAV(const char * f) {
	return FSOUND_Sample_Load(0, f,0, 0, 0);
}

Mix_Music * Mix_LoadMUS(const char *f){
	return FMUSIC_LoadSong(f);
}

void Mix_HaltMusic(void)
{
    stopChannel(Music);
    musicPaused = false;
    lastPlayed = NULL;
}

void Mix_PauseMusic(void)
{
    if (!lastPlayed || musicPaused) return;
    if (backend == AudioNdsp) ndspChnSetPaused(Music, true);
    else stopChannel(Music);
    musicPaused = true;
}

int Mix_PausedMusic(void)
{
    return musicPaused;
}

void Mix_ResumeMusic(void)
{
    if (!lastPlayed || !musicPaused || suspended) return;
    if (backend == AudioNdsp) {
        ndspChnSetPaused(Music, false);
        musicPaused = false;
    } else {
        Mix_PlayMusic(lastPlayed, lastPlayed->loop);
    }
}

const char * Mix_GetError(){
	return SDL_GetError();
}
