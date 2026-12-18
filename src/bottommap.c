#include "jymain.h"

#ifdef __3DS__
extern const unsigned char bottom_background_png[];
extern const u32 bottom_background_png_size;
extern const unsigned char map_detail_png[];
extern const u32 map_detail_png_size;
extern const unsigned char map_overview_png[];
extern const u32 map_overview_png_size;
extern const unsigned char bottom_buttons_png[];
extern const u32 bottom_buttons_png_size;

enum { ScreenW = 320, ScreenH = 240, ViewW = 232, ButtonW = 84, ButtonH = 30 };
#ifdef JY_CLZR
enum { MapLeft = 0, MapTop = 0, MapWidth = 960, MapHeight = 960 };
#else
enum { MapLeft = 38, MapTop = 104, MapWidth = 1085, MapHeight = 1130 };
#endif
enum MapZoom { Native, TwoThirds, HalfSize, OneThird, Overview };
enum ButtonStyle { Jade, Cinnabar, Disabled };
// Number of half source pixels per screen pixel at each cropped zoom level.
#ifdef JY_CLZR
static const char *const zoomMaps[] = {
    "romfs:/pic/world.png", "romfs:/pic/world-640.png",
    "romfs:/pic/world-480.png", "romfs:/pic/world-320.png"
};
#endif
static enum MapZoom zoom = Overview;
static SDL_Surface *detail, *overview, *scaledMap;
static SDL_Surface *background, *buttons, *frame;
static char versionLabel[16];
static const SDL_Rect mapWindow = {16, 9, 201, 209};
static const SDL_Color ivory = {246, 229, 190, 0};
static const SDL_Color mutedIvory = {188, 170, 136, 0};
static const SDL_Color ink = {57, 38, 24, 0};
static int playerX = -1, playerY = -1;
static int boatX = -1, boatY = -1;
static int viewX, viewY;
static bool followPlayer = true, dragging;
static touchPosition lastTouch;
static bool dirty;
static bool mapVisible = false, confirming, touchHeld;
static const SDL_Rect visibilityButton = {ViewW + 2, 52, 84, 30};
static const SDL_Rect zoomInButton = {ViewW + 2, 90, 84, 30};
static const SDL_Rect zoomOutButton = {ViewW + 2, 128, 84, 30};
static const SDL_Rect restartButton = {ViewW + 2, 166, 84, 30};
static const SDL_Rect editorButton = {ViewW + 2, 204, 84, 30};
static bool editorEnabled, editorRequested, editing;

enum BottomAction { NoAction, VisibilityAction, RestartAction, ZoomInAction, ZoomOutAction, EditorAction };
static enum BottomAction pressed;

void EnableBottomEditor(bool enabled)
{
    if (editorEnabled == enabled) return;
    editorEnabled = enabled;
    if (!enabled) {
        editorRequested = false;
        if (pressed == EditorAction) pressed = NoAction;
    }
    dirty = true;
    DrawBottomMap(false);
}

bool TakeEditorRequest(void)
{
    bool requested = editorRequested;
    editorRequested = false;
    return requested;
}

static bool Contains(SDL_Rect r, touchPosition p)
{
    return p.px >= r.x && p.px < r.x + r.w && p.py >= r.y && p.py < r.y + r.h;
}

static int ViewStep(void)
{
#ifdef JY_CLZR
    // Each level has labels drawn at display resolution.
    return 2;
#else
    static const int steps[] = {2, 3, 4, 6};
    return steps[zoom];
#endif
}

static bool CanOpenEditor(void)
{
    return editorEnabled && !confirming;
}

static enum BottomAction HitButton(const touchPosition *p)
{
    if (CanOpenEditor() && Contains(editorButton, *p)) return EditorAction;
    const SDL_Rect buttons[] = {visibilityButton, restartButton, zoomInButton, zoomOutButton};
    for (int i = 0; i < (confirming || !mapVisible ? 2 : 4); ++i) {
        enum BottomAction action = VisibilityAction + i;
        if (action == ZoomInAction && (!detail || zoom == Native)) continue;
        if (action == ZoomOutAction && (!detail || zoom == Overview)) continue;
        if (Contains(buttons[i], *p)) return action;
    }
    return NoAction;
}

bool PollBottomTouch(void)
{
    if (!frame || editing) return false;
    if (hidKeysHeld() & KEY_TOUCH) {
        touchPosition pos;
        hidTouchRead(&pos);
        enum BottomAction hit = HitButton(&pos);
        if (!touchHeld) {
            pressed = hit;
            dragging = mapVisible && !confirming && detail && zoom != Overview &&
                pos.px >= mapWindow.x && pos.px < mapWindow.x + mapWindow.w &&
                pos.py >= mapWindow.y && pos.py < mapWindow.y + mapWindow.h;
        } else if (dragging) {
            int dx = (int)lastTouch.px - pos.px;
            int dy = (int)lastTouch.py - pos.py;
            if (dx || dy) {
                int step = ViewStep();
                followPlayer = false;
                // Keep half-pixel offsets so short drags accumulate at 2/3 scale.
                viewX += dx * step;
                viewY += dy * step;
                dirty = true;
                DrawBottomMap(false);
            }
        } else if (hit != pressed) {
            pressed = NoAction;
        }
        lastTouch = pos;
        touchHeld = true;
        return false;
    }
    if (!touchHeld) return false;
    touchHeld = false;
    dragging = false;
    enum BottomAction action = pressed;
    pressed = NoAction;
    if (action == NoAction) return false;
    if (action == EditorAction) {
        editorRequested = CanOpenEditor();
        return false;
    }
    bool restart = confirming && action == VisibilityAction;
    if (confirming) {
        confirming = false;
        if (restart) mapVisible = false;
    } else if (action == RestartAction) confirming = true;
    else if (action == ZoomInAction || action == ZoomOutAction) {
        enum MapZoom next = zoom + (action == ZoomInAction ? -1 : 1);
#ifdef JY_CLZR
        if (next != Overview) {
            SDL_Surface *map = IMG_Load(zoomMaps[next]);
            if (!map) {
                JY_Error("Cannot load %s: %s", zoomMaps[next], SDL_GetError());
                return false;
            }
            SDL_FreeSurface(detail);
            detail = map;
        }
#endif
        zoom = next;
        followPlayer = true;
    }
    else mapVisible = !mapVisible;
    dirty = true;
    DrawBottomMap(false);
    return restart;
}

bool BottomConfirming(void) { return confirming; }

void ResetBottomTouch(void)
{
    pressed = NoAction;
    dragging = false;
    touchHeld = true; // Ignore any touch held through sleep.
}

static void Caption(SDL_Rect box, const char *text, int size, SDL_Color color)
{
    TTF_Font *font = GetFont("romfs:/font/simsun.ttf", size);
    SDL_Surface *label = font ? TTF_RenderUTF8_Blended(font, text, color) : NULL;
    if (label) {
        SDL_Rect pos = {box.x + (box.w-label->w)/2, box.y + (box.h-label->h)/2, 0, 0};
        SDL_BlitSurface(label, NULL, frame, &pos);
        SDL_FreeSurface(label);
    }
}

void SetBottomVersion(const char *version)
{
    if (version && *version) snprintf(versionLabel, sizeof(versionLabel), "v%s", version);
    else versionLabel[0] = '\0';
    dirty = true;
}

static void DrawBottomBackground(void)
{
    if (background) SDL_BlitSurface(background, NULL, frame, NULL);
    else SDL_FillRect(frame, NULL, 0xd5ae);
    if (versionLabel[0])
        Caption((SDL_Rect){ViewW + 2, 5, ButtonW, 18}, versionLabel, 13, ivory);
}

static void ButtonBase(SDL_Rect box, enum ButtonStyle style)
{
    if (buttons) {
        SDL_Rect source = {0, style * ButtonH, ButtonW, ButtonH};
        SDL_Rect dest = box;
        SDL_BlitSurface(buttons, &source, frame, &dest);
    } else {
        static const Uint16 colors[] = {0x2265, 0x6800, 0x2904};
        SDL_FillRect(frame, &box, colors[style]);
    }
}

static void DrawButton(SDL_Rect box, enum ButtonStyle style, const char *text)
{
    ButtonBase(box, style);
    Caption(box, text, 15, style == Disabled ? mutedIvory : ivory);
}

static SDL_Surface *LoadBottomImage(const unsigned char *data, u32 size, const char *name)
{
    SDL_RWops *source = SDL_RWFromConstMem(data, (int)size);
    SDL_Surface *image = source ? IMG_Load_RW(source, 1) : NULL;
    if (!image) JY_Error("Cannot decode bottom-screen %s: %s", name, SDL_GetError());
    return image;
}

void InitBottomMap(void)
{
    frame = SDL_CreateRGBSurface(SDL_SWSURFACE, ScreenW, ScreenH, 16, 0xf800, 0x07e0, 0x001f, 0);
    if (!frame) return;
    SDL_Surface *image = LoadBottomImage(bottom_background_png, bottom_background_png_size, "background");
    if (image) background = SDL_ConvertSurface(image, frame->format, SDL_SWSURFACE);
    SDL_FreeSurface(image);
    buttons = LoadBottomImage(bottom_buttons_png, bottom_buttons_png_size, "buttons");
#ifdef JY_CLZR
    overview = IMG_Load("romfs:/pic/overview.png");
    detail = IMG_Load(zoomMaps[Native]);
#else
    overview = LoadBottomImage(map_overview_png, map_overview_png_size, "map overview");
    detail = LoadBottomImage(map_detail_png, map_detail_png_size, "detail map");
    if (detail) {
        SDL_PixelFormat *format = detail->format;
        // Stretch between matching RGBA surfaces, then blend the ink over the parchment.
        scaledMap = SDL_CreateRGBSurface(SDL_SWSURFACE, mapWindow.w, mapWindow.h,
            format->BitsPerPixel, format->Rmask, format->Gmask, format->Bmask, format->Amask);
        if (!scaledMap) {
            JY_Error("Cannot allocate scaled map: %s", SDL_GetError());
            SDL_FreeSurface(detail);
            detail = NULL;
        }
    }
#endif
    dirty = true;
    gfxSetScreenFormat(GFX_BOTTOM, GSP_RGB565_OES);
}

void FreeBottomMap(void)
{
    SDL_FreeSurface(frame);
    SDL_FreeSurface(background);
    SDL_FreeSurface(buttons);
    SDL_FreeSurface(overview);
    SDL_FreeSurface(detail);
    SDL_FreeSurface(scaledMap);
    frame = background = buttons = overview = detail = scaledMap = NULL;
}

void SetMapPosition(int x, int y, int bx, int by)
{
    if (playerX == x && playerY == y && boatX == bx && boatY == by) return;
    if ((playerX != x || playerY != y) && (!dragging || x < 0 || y < 0))
        followPlayer = true;
    playerX = x;
    playerY = y;
    boatX = bx;
    boatY = by;
    if (mapVisible && !confirming) dirty = true;
}

typedef struct { int x, y; } MapPoint;

// Both markers use the same source map and crop, including after dragging.
static MapPoint MapSource(int x, int y)
{
#ifdef JY_CLZR
    int extent = zoom != Overview && detail ? detail->w : MapWidth;
    return (MapPoint){(x * 2 + 1) * extent / MapWidth, (y * 2 + 1) * extent / MapHeight};
#else
    // Printed origin and 450 ticks on the original map.
    return (MapPoint){85 + (x * 957 + 225) / 450, 145 + (y * 1030 + 225) / 450};
#endif
}

static bool ProjectMarker(MapPoint src, SDL_Rect crop, MapPoint *point)
{
    int dx = src.x - crop.x, dy = src.y - crop.y;
    if (dx < 0 || dx >= crop.w || dy < 0 || dy >= crop.h) return false;
    point->x = mapWindow.x + dx * mapWindow.w / crop.w;
    point->y = mapWindow.y + dy * mapWindow.h / crop.h;
    return true;
}

static void DrawBoatMarker(MapPoint pos)
{
    // Blue sail and hull with an ivory edge for both parchment and ocean.
    static const char shape[][14] = {
        "     ...     ",
        "    .##.     ",
        "   .###..    ",
        "  .####.#.   ",
        " .#####.##.  ",
        ".######.###. ",
        "......#......",
        ".###########.",
        " .#########. ",
        "  .........  "
    };
    for (int row = 0; row < 10; ++row) {
        for (int col = 0; col < 13; ++col) {
            char c = shape[row][col];
            if (c == ' ') continue;
            SDL_Rect pixel = {pos.x + col - 6, pos.y + row - 5, 1, 1};
            SDL_FillRect(frame, &pixel, c == '#' ? 0x0293 : 0xff9a);
        }
    }
}

static void DrawCoordinates(int left, int width, const char *text, SDL_Color color)
{
    SDL_Rect border = {left, 222, width, 13};
    SDL_Rect plate = {left+1, 223, width-2, 11};
    SDL_FillRect(frame, &border, 0xb44a);
    SDL_FillRect(frame, &plate, 0xd58f);
    Caption(border, text, 10, color);
}

static void PresentBottom(void);

void DrawBottomMap(bool force)
{
    if (!frame || (!force && !dirty)) return;
    if (editing) {
        PresentBottom();
        return;
    }
    DrawBottomBackground();
    bool located = playerX >= 0 && playerX < 480 && playerY >= 0 && playerY < 480;
    bool show = mapVisible && !confirming;
    bool hasBoat = boatX >= 0 && boatX < 480 && boatY >= 0 && boatY < 480;
    MapPoint player = MapSource(playerX, playerY);
    SDL_Rect crop = {MapLeft, MapTop, MapWidth, MapHeight};
    if (show && detail && zoom != Overview) {
        int step = ViewStep();
        crop.w = mapWindow.w * step / 2;
        crop.h = mapWindow.h * step / 2;
        if (followPlayer) {
            viewX = 2 * (located ? player.x : detail->w / 2) - crop.w;
            viewY = 2 * (located ? player.y : detail->h / 2) - crop.h;
        }
        viewX = limitX(viewX, 0, 2 * (detail->w - crop.w));
        viewY = limitX(viewY, 0, 2 * (detail->h - crop.h));
        crop.x = viewX / 2;
        crop.y = viewY / 2;
        SDL_Rect dest = mapWindow;
        if (step == 2) SDL_BlitSurface(detail, &crop, frame, &dest);
        else if (SDL_SoftStretch(detail, &crop, scaledMap, NULL) == 0)
            SDL_BlitSurface(scaledMap, NULL, frame, &dest);
    } else if (show && overview) {
        SDL_Rect dest = mapWindow;
        SDL_BlitSurface(overview, NULL, frame, &dest);
    }
    if (show && located) {
        MapPoint hero, boat;
        bool heroVisible = ProjectMarker(player, crop, &hero);
        int radius = 4;
        SDL_SetClipRect(frame, &mapWindow);
        if (hasBoat && ProjectMarker(MapSource(boatX, boatY), crop, &boat)) {
            // Keep both positions exact, including when the player is aboard.
            if (heroVisible && abs(hero.x - boat.x) < 11 && abs(hero.y - boat.y) < 10)
                radius = 2;
            DrawBoatMarker(boat);
        }
        if (heroVisible) {
            for (int dy = -radius; dy <= radius; ++dy) {
                for (int dx = -radius; dx <= radius; ++dx) {
                    int distance = dx * dx + dy * dy;
                    if (distance <= radius * radius) {
                        SDL_Rect pixel = {hero.x + dx, hero.y + dy, 1, 1};
                        SDL_FillRect(frame, &pixel, distance <= (radius-1)*(radius-1) ? 0xa9a4 : 0xff59);
                    }
                }
            }
        }
        SDL_SetClipRect(frame, NULL);
        char coords[24];
        snprintf(coords, sizeof(coords), "%d, %d", playerX, playerY);
        DrawCoordinates(15, 58, coords, ink);
        if (hasBoat) {
            snprintf(coords, sizeof(coords), "船 %d, %d", boatX, boatY);
            DrawCoordinates(147, 70, coords, (SDL_Color){8, 55, 100, 0});
        }
    }
    DrawButton(visibilityButton, confirming ? Cinnabar : Jade,
               confirming ? "确认重启" : (mapVisible ? "关闭地图" : "打开地图"));
    DrawButton(restartButton, confirming ? Jade : Cinnabar, confirming ? "取消" : "重启游戏");
    DrawButton(editorButton, CanOpenEditor() ? Jade : Disabled, "修改器");
    if (!confirming && mapVisible) {
        static const char *const zoomLabels[] = {"原始", "2/3 倍", "0.5 倍", "1/3 倍", "全图"};
        Caption((SDL_Rect){ViewW + 2, 24, ButtonW, 24}, zoomLabels[detail ? zoom : Overview], 13, ivory);
        DrawButton(zoomInButton, detail && zoom != Native ? Jade : Disabled, "放大");
        DrawButton(zoomOutButton, detail && zoom != Overview ? Jade : Disabled, "缩小");
    }
    if (confirming) {
        Caption((SDL_Rect){16, 88, 201, 32}, "确定要重启游戏吗？", 15, ink);
        Caption((SDL_Rect){16, 120, 201, 32}, "未保存的进度将丢失", 15, ink);
    }
    PresentBottom();
}

static void PresentBottom(void)
{
    u16 *pixels = (u16 *)gfxGetFramebuffer(GFX_BOTTOM, GFX_LEFT, NULL, NULL);
    if (!pixels) return;
    for (int y = 0; y < ScreenH; ++y) {
        const u16 *row = (const u16 *)((const u8 *)frame->pixels + y * frame->pitch);
        for (int x = 0; x < ScreenW; ++x)
            pixels[x * ScreenH + ScreenH - 1 - y] = row[x];
    }
    GSPGPU_FlushDataCache(pixels, ScreenW * ScreenH * sizeof(*pixels));
    gfxScreenSwapBuffers(GFX_BOTTOM, false);
    dirty = false;
}

// Panel strings come from the GBK Lua scripts and the game's character records.
static void PanelText(SDL_Rect box, const char *text, int size, SDL_Color color, int align)
{
    Uint16 unicode[96] = {0};
    if (!text || strlen(text) >= 96) return;
    JY_CharSet(text, (char *)unicode, 3);
    TTF_Font *font = GetFont("romfs:/font/simsun.ttf", size);
    SDL_Surface *label = font ? TTF_RenderUNICODE_Blended(font, unicode, color) : NULL;
    if (!label) return;
    int offset = align < 0 ? 9 : align > 0 ? box.w-label->w-9 : (box.w-label->w)/2;
    SDL_Rect pos = {box.x + offset, box.y + (box.h-label->h)/2, 0, 0};
    SDL_SetClipRect(frame, &box);
    SDL_BlitSurface(label, NULL, frame, &pos);
    SDL_SetClipRect(frame, NULL);
    SDL_FreeSurface(label);
}

static void DrawControl(SDL_Rect box, const char *style, const char *text, const char *value)
{
    const SDL_Color seal = {133, 46, 26, 0};
    if (!strcmp(style, "row") || !strcmp(style, "arrow")) {
        SDL_Rect inner = {box.x+1,box.y+1,box.w-2,box.h-2};
        SDL_FillRect(frame, &box, 0xb4af);
        SDL_FillRect(frame, &inner, 0xff16);
        PanelText(box, text, 15, ink, value ? -1 : 0);
        if (value) PanelText(box, value, 15, seal, 1);
    } else if (!strcmp(style, "title")) {
        PanelText(box, text, 17, seal, 0);
    } else if (!strcmp(style, "note")) {
        PanelText(box, text, 14, ink, 0);
    } else if (!strcmp(style, "side")) {
        PanelText(box, text, 14, ivory, 0);
    } else {
        enum ButtonStyle kind = !strcmp(style, "red") ? Cinnabar :
                                !strcmp(style, "off") ? Disabled : Jade;
        ButtonBase(box, kind);
        PanelText(box, text, 15, kind == Disabled ? mutedIvory : ivory, 0);
    }
}

// Lua owns the pending edits. Only return a control when a touch starts and
// ends inside the same box. B returns zero without selecting anything.
int HAPI_EditorPanel(lua_State *L)
{
    if (lua_isnoneornil(L, 1)) {
        editing = false;
        ResetBottomTouch();
        DrawBottomMap(true);
        return 0;
    }
    luaL_checktype(L, 1, LUA_TTABLE);
    SDL_Rect targets[24] = {0};
    int count = (int)lua_objlen(L, 1);
    if (count > 24 || !frame) return luaL_error(L, "Invalid editor panel");
    DrawBottomBackground();
    for (int i=0; i<count; ++i) {
        lua_rawgeti(L, 1, i+1);
        int control = lua_gettop(L);
        for (int j=1; j<=8; ++j) lua_rawgeti(L, control, j);
        SDL_Rect box = {luaL_checkint(L,-8), luaL_checkint(L,-7),
                        luaL_checkint(L,-6), luaL_checkint(L,-5)};
        DrawControl(box, luaL_checkstring(L,-4), luaL_checkstring(L,-3), lua_tostring(L,-2));
        if (lua_toboolean(L,-1)) targets[i] = box;
        lua_pop(L, 9);
    }
    editing = true;
    PresentBottom();
    int selected = 0;
    for (;;) {
        int key = JY_GetKey();
        if (key == SDLK_ESCAPE) {
            selected = 0;
            break;
        }
        if (hidKeysHeld() & KEY_TOUCH) {
            touchPosition pos;
            hidTouchRead(&pos);
            if (!touchHeld) {
                for (int i=0; i<count; ++i)
                    if (Contains(targets[i], pos)) selected = i+1;
            } else if (selected && !Contains(targets[selected-1], pos)) {
                selected = 0;
            }
            touchHeld = true;
        } else {
            touchHeld = false;
            if (selected) break;
        }
        SDL_Delay(16);
    }
    lua_pushinteger(L, selected);
    return 1;
}
#endif
