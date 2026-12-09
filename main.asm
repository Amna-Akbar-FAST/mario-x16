; File:mario.asm
; Author:Amna
; Module:1-Program Skeleton & DOS Setup
; Description:Video Mode 13h & Display Primitives 
; Target:NASM Assembler -> DOSBox (16-bit Real Mode)
[org 0x100]    
;                        SYSTEM CONSTANTS & DEFINITIONS (EQU Statements)

;1.Display & Grid Constants 
SCREEN_WIDTH  equ 320         ; VGA Mode 13h width in pixels
SCREEN_HEIGHT  equ 200         ; VGA Mode 13h height in pixels
TILE_SIZE      equ 16          ; Standard tile dimensions (16x16)
GRID_COLS      equ 20          ; Visible tile columns per screen
GRID_ROWS      equ 12          ; Visible tile rows per screen
HUD_HEIGHT     equ 16          ; Reserved top strip height (map row 0)
LEVEL_WIDTH_TILES  equ 60          ; Minimum level width in tiles
LEVEL_WIDTH_PX    equ 960         ; Level width in pixels (60 * 16)
MAX_CAMERA_X      equ 640         ; Camera max offset (LEVEL_WIDTH_PX - 320)
COLOR_TRANSPARENT  equ 0           ; Index 0 reserved for transparency

;2.Keyboard Scan Codes
KEY_LEFT     equ 4Bh         ; Left Arrow
KEY_RIGHT     equ 4Dh         ; Right Arrow
KEY_UP        equ 48h         ; Up Arrow
KEY_DOWN      equ 50h         ; Down Arrow
KEY_SPACE     equ 39h         ; Spacebar (Jump)
KEY_LSHIFT    equ 2Ah         ; Left Shift (Run)
KEY_P         equ 19h         ; 'P' Key (Pause)
KEY_ENTER     equ 1Ch         ; Enter Key
KEY_ESC        equ 01h         ; Escape Key

;3.Game Limits & Rules
START_LIVES    equ 3           ; Default starting lives
MAX_LIVES      equ 99          ; Maximum life cap
HP_SMALL       equ 1           ; Small Mario health
HP_SUPER      equ 2           ; Super Mario max health
START_TIME    equ 300         ; Level timer countdown (seconds)
MAX_SCORE      equ 999999      ; Maximum score cap
MAX_ACTIVE_ENEMIES  equ 8           ; Max active on-screen enemies
CAMERA_MID_X   equ 160         ; Mid-screen boundary for camera scroll

;4.Physics Constants in 12.4 Fixed-Point Format (12-bit int, 4-bit frac = 1/16 px)
PHYS_ACCEL        equ 0002h     ; Walk acceleration (0.125 px/frame)
PHYS_FRICTION     equ 0001h     ; Friction decel (0.0625 px/frame)
PHYS_MAX_WALK     equ 0018h     ; Max walk speed (1.5 px/frame)
PHYS_MAX_RUN      equ 0028h     ; Max run speed (2.5 px/frame)
PHYS_GRAVITY      equ 0004h     ; Gravity per frame (0.25 px/frame)
PHYS_JUMP_START   equ 0FFA8h    ; Initial jump speed (-5.5 px/frame)
PHYS_JUMP_CUTOFF  equ 0FFE0h    ; Variable jump cut-off (-2.0 px/frame)
PHYS_MAX_FALL     equ 0040h     ; Max terminal fall speed (4.0 px/frame)
PHYS_STOMP_BOUNCE equ 0FFD0h    ; Stomp bounce speed (-3.0 px/frame)

;5.Enemy & Shell Constants (Phase 4 - Step 2)
ENEMY_REC_SIZE      equ 12          ; Bytes per enemy record
ETYPE_NONE          equ 0
ETYPE_GOOMBA        equ 1
ETYPE_KOOPA         equ 2

ESTATE_INACTIVE     equ 0           ; Waiting > 1 tile off right screen edge
ESTATE_WALKING      equ 1
ESTATE_FLAT         equ 2           ; Flattened Goomba (~1s timer)
ESTATE_SHELL_IDLE   equ 3           ; Stationary Koopa shell
ESTATE_SHELL_SLIDE  equ 4           ; Sliding Koopa shell

DIR_LEFT            equ -1
DIR_RIGHT           equ 1

GOOMBA_SPEED        equ 0008h       ; 0.5 px/frame (12.4)
KOOPA_SPEED         equ 000Ch       ; 0.75 px/frame (12.4)
SHELL_SPEED         equ 0030h       ; 3.0 px/frame (12.4)
PHYS_STOMP_HIGH     equ 0FFB8h      ; Higher bounce when Space is held (-4.5 px/frame)

FLAT_TIME_TICKS     equ 18          ; ~1 second at 18.2 FPS
SHELL_GRACE_TICKS   equ 8           ; 8 frames immunity after kicking shell
INVULN_TIME_TICKS   equ 36          ; ~2 seconds invulnerability at 18.2 FPS
;6.Cutscene & Death Sequence Constants (Phase 5 - Step 3)
STATE_DYING         equ 7           ; 1.5s death hop-and-fall cutscene state
DEATH_ANIM_TICKS    equ 27          ; 1.5 seconds at 18.2 FPS (27 frames)
DEATH_HOP_VY        equ 0FFC0h      ; Initial upward death hop (-4.0 px/frame)
FLAGPOLE_BONUS_PTS  equ 1000        ; Base points for grabbing the flagpole


; PROGRAM ENTRY POINT & CODE LOGIC
; PROGRAM ENTRY POINT & CODE LOGIC
Start:
    mov ax, cs
    mov ds, ax
    mov es, ax

    call SetupProgram               ; Mode 13h, FrameBuffer, INT 09h, INT 08h

    ; Start on Title Screen
    mov byte [game_state], STATE_TITLE
    mov word [state_timer], 0
    mov byte [title_menu_selection], 0

GameMasterLoop:
    call WaitNextFrame              ; Lock loop speed to hardware timer (18.2 FPS)
    inc word [frame_counter]
    call ProcessGameControls        ; Update held & rising-edge input flags

    ; Dispatch based on current game_state
   ; Dispatch based on current game_state
    mov al, [game_state]
    cmp al, STATE_TITLE
    jne .not_title
    jmp .do_title
.not_title:
    cmp al, STATE_PLAYING
    jne .not_playing
    jmp .do_playing
.not_playing:
    cmp al, STATE_PAUSED
    jne .not_paused
    jmp .do_paused
.not_paused:
    cmp al, STATE_LIFE_LOST
    jne .not_life_lost
    jmp .do_life_lost
.not_life_lost:
    cmp al, STATE_FLAGPOLE
    jne .not_flagpole
    jmp .do_flagpole
.not_flagpole:
    cmp al, STATE_LEVEL_CLEAR
    jne .not_level_clear
    jmp .do_level_clear
.not_level_clear:
    cmp al, STATE_GAME_OVER
    jne .not_game_over
    jmp .do_game_over
.not_game_over:
    cmp al, STATE_DYING
    jne .not_dying
    jmp .do_dying
.not_dying:
    jmp GameMasterLoop

; -------------------------------------------------------------------------
; STATE 0: TITLE SCREEN (Menu Navigation + Start/Exit)
; -------------------------------------------------------------------------
.do_title:
    ; Up/Down arrow selection between START GAME (0) and EXIT (1)
    cmp byte [ctrl_up_pressed], 1
    jne .title_check_down
    mov byte [title_menu_selection], 0
.title_check_down:
    cmp byte [ctrl_down_pressed], 1
    jne .title_check_esc
    mov byte [title_menu_selection], 1
.title_check_esc:
    cmp byte [ctrl_esc_pressed], 1
    je .exit_to_dos

    call DrawTitleScreen

    ; Wait for fresh ENTER key press (scan code 1Ch)
    cmp byte [ctrl_enter_pressed], 1
    je .title_enter_hit
    jmp GameMasterLoop

.title_enter_hit:
    ; If EXIT is selected, restore DOS vectors & exit cleanly
    cmp byte [title_menu_selection], 1
    je .exit_to_dos

    ; Initialize a fresh New Game
    call ResetFullGame
    call ResetLevelAndMario
    mov byte [game_state], STATE_PLAYING
    jmp GameMasterLoop

.exit_to_dos:
    jmp CleanExit

; -------------------------------------------------------------------------
; STATE 1: ACTIVE GAMEPLAY
; -------------------------------------------------------------------------
.do_playing:
    ; Check ESC (rising edge) to return to Title Screen
    cmp byte [ctrl_esc_pressed], 1
    jne .check_pause_key
    mov byte [game_state], STATE_TITLE
    jmp GameMasterLoop

.check_pause_key:
    ; Check Pause toggle ('P' key rising edge)
    cmp byte [ctrl_pause_pressed], 1
    jne .run_gameplay
    mov byte [game_state], STATE_PAUSED
    jmp GameMasterLoop

.run_gameplay:
    ; 1. Update Level Timer (18.2 Hz real-time clock)
    call UpdateGameClock
    cmp word [level_time], 0
    jne .run_entities
    mov byte [mario_dead_flag], 1

.run_entities:
    ; 2. Physics, Input & Block/Coin Collisions
    call UpdateMarioPhysics
    call CheckMapCoinCollect

    ; 3. Camera, Enemies & Power-ups
    call UpdateCamera
    call UpdateEnemies
    call ResolveMarioEnemies
    call UpdateMushroom

    ; 4. Check Flagpole Win Trigger (World X >= 896 / col 56)
    mov ax, [mario_world_x]
    sar ax, 4
    cmp ax, 896
    jb .check_death

    ; Trigger Flagpole Sequence
    mov byte [game_state], STATE_FLAGPOLE
    mov word [state_timer], 0
    mov word [mario_vx], 0
    mov word [mario_vy], 0
    jmp .render_playing

.check_death:
    ; Check if Mario died this frame (pit fall, timer=0, or enemy hit as small)
    cmp byte [mario_dead_flag], 1
    jne .render_playing

    ; Trigger 1.5-second death hop-and-fall cutscene (STATE_DYING)
    mov byte [mario_dead_flag], 0
    mov byte [game_state], STATE_DYING
    mov word [state_timer], DEATH_ANIM_TICKS
    mov word [mario_vx], 0
    mov word [mario_vy], DEATH_HOP_VY
    jmp GameMasterLoop

.render_playing:
    push COLOR_SKY
    call ClearFrameBuffer
    call DrawScrolledMap
    call DrawMushroom
    call DrawEnemies
    call DrawMarioAnimated
    call DrawHUD
    call FlipFrameBuffer
    jmp GameMasterLoop

; -------------------------------------------------------------------------
; STATE 2: PAUSED
; -------------------------------------------------------------------------
.do_paused:
    ; Render frozen game world underneath pause overlay
    push COLOR_SKY
    call ClearFrameBuffer
    call DrawScrolledMap
    call DrawMushroom
    call DrawEnemies
    call DrawMarioAnimated
    call DrawHUD
    call DrawPauseOverlay             ; Calls FlipFrameBuffer internally

    ; Check 'P' key (rising edge) to unpause
    cmp byte [ctrl_pause_pressed], 1
    jne .paused_done
    mov byte [game_state], STATE_PLAYING
.paused_done:
    jmp GameMasterLoop

; -------------------------------------------------------------------------
; STATE 3: LIFE LOST ("WORLD 1-1 / LIVES LEFT")
; -------------------------------------------------------------------------
.do_life_lost:
    call DrawLifeLostScreen

    dec word [state_timer]
    jnz GameMasterLoop

    ; Timer expired: check remaining lives
    cmp byte [lives], 0
    je .trigger_game_over

    ; Respawn at start of level
    call ResetLevelAndMario
    mov byte [game_state], STATE_PLAYING
    jmp GameMasterLoop

.trigger_game_over:
    mov byte [game_state], STATE_GAME_OVER
    mov word [state_timer], 72        ; ~4 seconds at 18.2 FPS
    jmp GameMasterLoop
; -------------------------------------------------------------------------
; STATE 7: 1.5s PLAYER DEATH HOP-AND-FALL CUTSCENE
; -------------------------------------------------------------------------
.do_dying:
    ; Brief 4-tick freeze frame at start of death before upward hop
    cmp word [state_timer], DEATH_ANIM_TICKS - 4
    jg .dying_render

    ; Apply gravity and update vertical position (ignores tile collisions)
    mov ax, [mario_vy]
    add ax, PHYS_GRAVITY
    cmp ax, PHYS_MAX_FALL
    jle .dying_store_vy
    mov ax, PHYS_MAX_FALL
.dying_store_vy:
    mov [mario_vy], ax
    add [mario_world_y], ax

.dying_render:
    push COLOR_SKY
    call ClearFrameBuffer
    call DrawScrolledMap
    call DrawMushroom
    call DrawEnemies
    call DrawMarioAnimated
    call DrawHUD
    call FlipFrameBuffer

    dec word [state_timer]
    jnz GameMasterLoop

    ; Cutscene complete: decrement lives and show "WORLD 1-1 / LIVES LEFT"
    dec byte [lives]
    mov byte [game_state], STATE_LIFE_LOST
    mov word [state_timer], 36        ; ~2 seconds at 18.2 FPS
    jmp GameMasterLoop
; -------------------------------------------------------------------------
; STATE 4: FLAGPOLE SLIDE & WALK TO CASTLE WITH TIME BONUS CONVERSION
; -------------------------------------------------------------------------
.do_flagpole:
    ; Award one-time flagpole grab bonus on first frame of slide
    cmp word [state_timer], 0
    jne .fp_slide_step
    mov word [level_clear_bonus], 0
    mov word [level_clear_bonus + 2], 0
    mov ax, [level_time]
    mov [level_clear_time_saved], ax
    push FLAGPOLE_BONUS_PTS
    call AddScore

.fp_slide_step:
    inc word [state_timer]

    ; Slide Mario down to ground Y = 144 (or 128 if Super Mario)
    mov bx, 144
    cmp byte [mario_form], 1
    jne .fp_check_y
    sub bx, 16
.fp_check_y:
    mov ax, [mario_world_y]
    sar ax, 4
    cmp ax, bx
    jge .fp_walk_to_castle

    ; Slide down 4 pixels per frame
    add word [mario_world_y], 0040h
    jmp .fp_render

.fp_walk_to_castle:
    ; Snap Y to ground and walk right toward end of level (X = 944)
    shl bx, 4
    mov [mario_world_y], bx
    mov byte [mario_facing], 0

    mov ax, [mario_world_x]
    sar ax, 4
    cmp ax, 944
    jge .fp_convert_time

    add word [mario_world_x], 0020h   ; Walk right 2 px/frame
    jmp .fp_render

.fp_convert_time:
    ; Convert remaining level_time into score (50 pts per second) smoothly
    cmp word [level_time], 0
    je .fp_finish

    ; Drain up to 5 seconds per frame so countdown is fast & visible on HUD
    mov cx, 5
    cmp word [level_time], 5
    jae .fp_drain_loop
    mov cx, [level_time]
.fp_drain_loop:
    dec word [level_time]
    add word [level_clear_bonus], 50
    adc word [level_clear_bonus + 2], 0
    push 50
    call AddScore
    loop .fp_drain_loop
    jmp .fp_render

.fp_finish:
    mov byte [game_state], STATE_LEVEL_CLEAR
    mov word [state_timer], 90        ; ~5 seconds (or press ENTER)
    jmp GameMasterLoop

.fp_render:
    push COLOR_SKY
    call ClearFrameBuffer
    call DrawScrolledMap
    call DrawMarioAnimated
    call DrawHUD
    call FlipFrameBuffer
    jmp GameMasterLoop

; -------------------------------------------------------------------------
; STATE 5: LEVEL COMPLETE & TIME BONUS TALLY
; -------------------------------------------------------------------------
.do_level_clear:
    call DrawLevelCompleteScreen

    ; Allow pressing ENTER (1Ch) to return immediately to Title Screen
    cmp byte [ctrl_enter_pressed], 1
    je .lc_to_title

    dec word [state_timer]
    jnz GameMasterLoop

.lc_to_title:
    mov byte [game_state], STATE_TITLE
    jmp GameMasterLoop

; -------------------------------------------------------------------------
; STATE 6: GAME OVER SCREEN
; -------------------------------------------------------------------------
.do_game_over:
    call DrawGameOverScreen

    ; Allow pressing ENTER (1Ch) to return immediately to Title Screen
    cmp byte [ctrl_enter_pressed], 1
    je .go_to_title

    dec word [state_timer]
    jnz GameMasterLoop

.go_to_title:
    mov byte [game_state], STATE_TITLE
    jmp GameMasterLoop

; Subroutine: SetupProgram
; Purpose: Initializes video mode, frame buffer, safe Ctrl+C exit, and hardware ISRs.
SetupProgram:
    push ax
    push dx
    push ds

    call InitVideoMode13h           ; Switch to VGA Mode 13h (320x200)
    call InitFrameBuffer            ; Allocate off-screen render buffer

    ; Route Ctrl+C / Ctrl+Break (INT 23h) to SafeBreakExit so vectors always restore
    mov ax, cs
    mov ds, ax
    mov dx, SafeBreakExit
    mov ah, 25h
    mov al, 23h
    int 21h

    call HookKeyboardISR            ; Hook INT 09h custom keyboard handler
    call HookTimerISR               ; Hook INT 08h system timer handler

    pop ds
    pop dx
    pop ax
    ret

; Handler: SafeBreakExit
; Purpose: Guarantees hardware vectors & text mode are restored if Ctrl+C occurs.
SafeBreakExit:
    jmp CleanExit

; Subroutine: CleanExit
; Purpose:    100% fail-safe restoration of INT 08h, INT 09h, allocated memory,
;             and 80x25 text mode across every exit path.
CleanExit:
    cli                             ; Protect vector restoration from IRQs
    mov ax, cs
    mov ds, ax
    mov es, ax
    sti

    ; 1. Restore original BIOS timer (INT 08h) and keyboard (INT 09h) vectors
    call UnhookTimerISR             ; Restores INT 08h if [timer_hooked] == 1
    call UnhookKeyboardISR          ; Restores INT 09h if hooked

    ; 2. Free allocated 64,000-byte off-screen frame buffer segment (if allocated)
    mov ax, [frame_buffer_seg]
    cmp ax, VGA_SEGMENT
    je .skip_free_fb
    mov dx, cs
    add dx, 1000h
    cmp ax, dx                      ; Skip DOS free if fallback CS+1000h was used
    je .skip_free_fb
    mov es, ax
    mov ah, 49h                     ; DOS Free Allocated Memory Block
    int 21h
.skip_free_fb:

    ; 3. Flush BIOS keyboard buffer so exit keypresses don't leak into DOS prompt
.flush_kbd_buf:
    mov ah, 01h
    int 16h
    jz .restore_screen
    mov ah, 00h
    int 16h
    jmp .flush_kbd_buf

.restore_screen:
    ; 4. Restore standard 80x25 color text mode (Mode 03h) and exit to DOS
    call RestoreTextMode
    mov ah, 4Ch                     ; INT 21h, AH=4Ch: Terminate Program
    mov al, 00h                     ; Return Code 0 (Clean exit)
    int 21h
; ==============================================================================
; MODULE 2: VIDEO MODE 13h & DISPLAY PRIMITIVES
; Author: Talia
; ==============================================================================

; Color Palette Constants
VGA_SEGMENT         equ 0A000h      ; VGA Mode 13h video memory segment
COLOR_BLACK         equ 00h         ; HUD background & outlines
COLOR_SKY           equ 35h         ; Sky blue background
COLOR_GROUND_TOP    equ 02h         ; Grass green layer
COLOR_GROUND_DIRT   equ 06h         ; Brown dirt layer
COLOR_BRICK         equ 2Ah         ; Brick block color
COLOR_QBLOCK        equ 2Ch         ; Question block yellow
COLOR_EMPTY_BLOCK   equ 16h         ; Empty/used block color
COLOR_PIPE_LIGHT    equ 2Fh         ; Pipe bright green
COLOR_PIPE_DARK     equ 02h         ; Pipe dark green
COLOR_COIN          equ 2Ch         ; Coin gold
COLOR_MARIO_RED     equ 28h         ; Mario hat & shirt
COLOR_MARIO_BLUE    equ 20h         ; Mario overalls
COLOR_MARIO_SKIN    equ 59h         ; Mario skin tone
COLOR_GOOMBA        equ 06h         ; Goomba brown
COLOR_KOOPA         equ 2Fh         ; Koopa shell green
COLOR_STAIR         equ 2Bh         ; Stair block tan
COLOR_FLAG          equ 0Ah         ; Flag pole green
COLOR_HUD_TEXT      equ 0Fh         ; White HUD text
COLOR_HEART         equ 28h         ; Red health heart
PALETTE_TEST_COUNT  equ 16          ; Number of colors in validation screen

; Procedure: InitVideoMode13h
; Purpose:   Switches display to VGA 320x200 256-color graphics mode (Mode 13h).
; Inputs:    None
; Outputs:   None
; Registers: Preserves ALL
InitVideoMode13h:
    push ax
    mov ah, 00h                     ; BIOS Set Video Mode
    mov al, 13h                     ; 320x200, 256 colors
    int 10h
    pop ax
    ret

; Procedure: RestoreTextMode
; Purpose:   Restores display to standard 80x25 text mode (Mode 03h).
; Inputs:    None
; Outputs:   None
; Registers: Preserves ALL
RestoreTextMode:
    push ax
    mov ah, 00h                     ; BIOS Set Video Mode
    mov al, 03h                     ; 80x25 color text mode
    int 10h
    pop ax
    ret

; Procedure: PutPixel
; Purpose:   Draws a single pixel at (x, y) using fast shift offset math.
; Inputs:    Stack parameters:
;              [bp+8] = x (0..319)
;              [bp+6] = y (0..199)
;              [bp+4] = color (0..255)
; Outputs:   Writes 1 byte to video memory 0A000h:(y*320 + x)
; Registers: Preserves ALL (cleans 6 bytes from stack)
PutPixel:
    push bp
    mov bp, sp
    push ax
    push bx
    push di
    push es

    ; Bounds check (unsigned compare handles negative and out-of-range values)
    mov ax, [bp+8]                  ; AX = x
    cmp ax, SCREEN_WIDTH
    jae putpixel_exit
    mov bx, [bp+6]                  ; BX = y
    cmp bx, SCREEN_HEIGHT
    jae putpixel_exit

    ; Set ES to active off-screen render buffer segment
    mov es, [render_target_seg]

    ; Offset = (y * 320) + x = (y << 8) + (y << 6) + x
    mov di, bx                      ; DI = y
    shl di, 8                       ; DI = y * 256
    shl bx, 6                       ; BX = y * 64
    add di, bx                      ; DI = y * 320
    add di, ax                      ; DI = y * 320 + x

    ; Write pixel color
    mov ax, [bp+4]                  ; AL = color
    mov [es:di], al

putpixel_exit:
    pop es
    pop di
    pop bx
    pop ax
    pop bp
    ret 6

; Procedure: FillRect
; Purpose:   Draws a solid filled rectangle of width w and height h at (x, y).
; Inputs:    Stack parameters:
;              [bp+12] = x (top-left X)
;              [bp+10] = y (top-left Y)
;              [bp+8]  = w (width in pixels)
;              [bp+6]  = h (height in pixels)
;              [bp+4]  = color (0..255)
; Outputs:   Writes w*h bytes to video memory
; Registers: Preserves ALL (cleans 10 bytes from stack)
FillRect:
    push bp
    mov bp, sp
    push ax
    push bx
    push cx
    push dx
    push di
    push es

    ; Check for valid positive width and height
    mov cx, [bp+8]                  ; CX = w
    cmp cx, 0
    jle fillrect_exit
    mov dx, [bp+6]                  ; DX = h
    cmp dx, 0
    jle fillrect_exit

    ; Set ES to VGA segment 0A000h and clear direction flag
    mov es, [render_target_seg]
    cld

    ; Starting offset: DI = (y << 8) + (y << 6) + x
    mov bx, [bp+10]                 ; BX = y
    mov di, bx                      ; DI = y
    shl di, 8                       ; DI = y * 256
    shl bx, 6                       ; BX = y * 64
    add di, bx                      ; DI = y * 320
    add di, [bp+12]                 ; DI = y * 320 + x

    mov al, [bp+4]                  ; AL = color

fillrect_row_loop:
    push di                         ; Save start of current row
    mov cx, [bp+8]                  ; CX = width
    rep stosb                       ; Fill row with color in AL
    pop di                          ; Restore start of current row
    add di, SCREEN_WIDTH            ; Move down one row (+320 bytes)
    dec dx                          ; Decrement remaining rows
    jnz fillrect_row_loop

fillrect_exit:
    pop es
    pop di
    pop dx
    pop cx
    pop bx
    pop ax
    pop bp
    ret 10

; Procedure: RenderPaletteScreen
; Purpose:   Displays solid blocks of all 16 game colors and a pixel border
;            to verify Mode 13h initialization, FillRect, and PutPixel.
; Inputs:    None
; Outputs:   Draws validation screen to VGA memory
; Registers: Preserves ALL
RenderPaletteScreen:
    push ax
    push bx
    push cx
    push dx
    push si

    ; 1. Fill screen with sky blue background
    push 0                          ; x = 0
    push 0                          ; y = 0
    push SCREEN_WIDTH               ; w = 320
    push SCREEN_HEIGHT              ; h = 200
    push COLOR_SKY                  ; color
    call FillRect

    ; 2. Draw top black HUD strip (row 0, height 16)
    push 0                          ; x = 0
    push 0                          ; y = 0
    push SCREEN_WIDTH               ; w = 320
    push HUD_HEIGHT                 ; h = 16
    push COLOR_BLACK                ; color
    call FillRect

    ; 3. Draw 16 framed color swatches (4 columns x 4 rows)
    xor si, si                      ; SI = table index (0..15)
    mov dx, 28                      ; DX = starting Y

palette_row_loop:
    mov cx, 32                      ; CX = starting X

palette_col_loop:
    ; Outer black border (52x32)
    push cx
    push dx
    push 52
    push 32
    push COLOR_BLACK
    call FillRect

    ; Inner color block (48x28)
    mov ax, cx
    add ax, 2
    push ax                         ; x + 2
    mov ax, dx
    add ax, 2
    push ax                         ; y + 2
    push 48                         ; w = 48
    push 28                         ; h = 28
    xor ah, ah
    mov al, [palette_test_table + si]
    push ax                         ; color
    call FillRect

    inc si
    cmp si, PALETTE_TEST_COUNT
    jae palette_pixel_line

    add cx, 68                      ; Next column X
    cmp cx, 300
    jb palette_col_loop

    add dx, 40                      ; Next row Y
    jmp palette_row_loop

    ; 4. Test PutPixel by drawing a white horizontal line at y = 190
palette_pixel_line:
    xor cx, cx                      ; CX = x (0..319)

palette_pixel_loop:
    push cx                         ; x
    push 190                        ; y
    push COLOR_HUD_TEXT             ; white color
    call PutPixel

    inc cx
    cmp cx, SCREEN_WIDTH
    jb palette_pixel_loop

    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret


; ==============================================================================
; MODULE 3: LEVEL MAP AND TILE DRAWING
; Author: Rayyan
; ==============================================================================

; Tile Code Constants (Appendix A.2)
TILE_SKY            equ 00h         ; Empty sky (non-solid)
TILE_GROUND         equ 01h         ; Ground block (solid)
TILE_BRICK          equ 02h         ; Breakable brick block (solid)
TILE_QBLOCK_COIN    equ 03h         ; Question block with coin (solid)
TILE_QBLOCK_MUSH    equ 04h         ; Question block with mushroom (solid)
TILE_EMPTY_BLOCK    equ 05h         ; Used/empty block (solid)
TILE_PIPE_TL        equ 06h         ; Pipe top-left (solid)
TILE_PIPE_TR        equ 07h         ; Pipe top-right (solid)
TILE_PIPE_BL        equ 08h         ; Pipe body-left (solid)
TILE_PIPE_BR        equ 09h         ; Pipe body-right (solid)
TILE_STAIR          equ 0Ah         ; Stair / flagpole base block (solid)
TILE_COIN           equ 0Bh         ; Free-floating coin (non-solid)
TILE_FLAGPOLE       equ 0Ch         ; Flagpole segment (non-solid, win trigger)

LEVEL_MAP_BYTES     equ LEVEL_WIDTH_TILES * GRID_ROWS ; 60 * 12 = 720 bytes

; Procedure: ResetMap
; Purpose:   Restores the working level map from the untouched original level map
;            using a fast block memory transfer (REP MOVSB).
; Inputs:    None
; Outputs:   Overwrites level_map_work with level_map_orig (720 bytes)
; Registers: Preserves ALL
ResetMap:
    push ax
    push cx
    push si
    push di
    push ds
    push es

    mov ax, cs
    mov ds, ax                      ; Ensure DS = CS (.COM single segment)
    mov es, ax                      ; Ensure ES = CS
    cld                             ; Forward direction

    mov si, level_map_orig          ; Source: original level layout
    mov di, level_map_work          ; Destination: active working level layout
    mov cx, LEVEL_MAP_BYTES         ; 720 bytes (60 cols x 12 rows)
    rep movsb                       ; Copy entire map in one block instruction

    pop es
    pop ds
    pop di
    pop si
    pop cx
    pop ax
    ret

; Procedure: GetTile
; Purpose:   Looks up the tile code in level_map_work at world pixel coordinates (px, py).
; Inputs:    Stack parameters:
;              [bp+6] = px (world X in pixels, 0..959)
;              [bp+4] = py (world Y in pixels, 0..191)
; Outputs:   AL = tile code at (px / 16, py / 16) (returns TILE_SKY if out of bounds)
; Registers: Modifies AX (return value in AL); preserves all other registers (cleans 4 bytes)
GetTile:
    push bp
    mov bp, sp
    push bx
    push cx
    push si

    ; Validate world pixel coordinates
    mov ax, [bp+6]                  ; AX = px
    cmp ax, LEVEL_WIDTH_PX          ; Must be < 960
    jae gettile_out_of_bounds

    mov bx, [bp+4]                  ; BX = py
    cmp bx, 192                     ; Must be < 192 (12 rows * 16 px)
    jae gettile_out_of_bounds

    ; Convert pixels to tile grid indices: col = px >> 4, row = py >> 4
    shr ax, 4                       ; AX = tile_col (0..59)
    shr bx, 4                       ; BX = tile_row (0..11)

    ; Compute 1D array offset: offset = (tile_row * 60) + tile_col
    ; Using shifts: row * 60 = (row * 64) - (row * 4) = (row << 6) - (row << 2)
    mov si, bx                      ; SI = tile_row
    shl si, 6                       ; SI = row * 64
    mov cx, bx
    shl cx, 2                       ; CX = row * 4
    sub si, cx                      ; SI = row * 60
    add si, ax                      ; SI = row * 60 + tile_col

    xor ah, ah
    mov al, [level_map_work + si]   ; Fetch tile byte from working map
    jmp gettile_done

gettile_out_of_bounds:
    mov ax, TILE_SKY                ; Default non-solid sky outside map bounds

gettile_done:
    pop si
    pop cx
    pop bx
    pop bp
    ret 4

; Procedure: DrawTile
; Purpose:   Renders a 16x16 tile graphic at screen coordinates (screen_x, screen_y)
;            based on the given tile code using FillRect primitives.
; Inputs:    Stack parameters:
;              [bp+8] = screen_x (top-left X on screen)
;              [bp+6] = screen_y (top-left Y on screen)
;              [bp+4] = tile_code (00h..0Ch)
; Outputs:   Draws 16x16 tile pixels to VGA memory
; Registers: Preserves ALL (cleans 6 bytes from stack)
DrawTile:
    push bp
    mov bp, sp
    push ax
    push bx
    push cx

    mov bx, [bp+8]                  ; BX = screen_x
    mov cx, [bp+6]                  ; CX = screen_y
    mov ax, [bp+4]                  ; AL = tile_code

    ; 1. Fill base 16x16 tile background with sky blue first
    push bx
    push cx
    push TILE_SIZE
    push TILE_SIZE
    push COLOR_SKY
    call FillRect

       ; Dispatch based on tile_code.
    ; Conditional jumps stay nearby; JMP handles the longer destination.

    cmp al, TILE_SKY
    jne .check_ground
    jmp drawtile_mid_exit

.check_ground:
    cmp al, TILE_GROUND
    jne .check_brick
    jmp drawtile_ground

.check_brick:
    cmp al, TILE_BRICK
    jne .check_qblock_coin
    jmp drawtile_brick

.check_qblock_coin:
    cmp al, TILE_QBLOCK_COIN
    je .draw_qblock
    cmp al, TILE_QBLOCK_MUSH
    jne .check_empty
.draw_qblock:
    jmp drawtile_qblock

.check_empty:
    cmp al, TILE_EMPTY_BLOCK
    jne .check_pipe_tl
    jmp drawtile_empty

.check_pipe_tl:
    cmp al, TILE_PIPE_TL
    je .draw_pipe_top
    cmp al, TILE_PIPE_TR
    jne .check_pipe_bl
.draw_pipe_top:
    jmp drawtile_pipe_top

.check_pipe_bl:
    cmp al, TILE_PIPE_BL
    je .draw_pipe_body
    cmp al, TILE_PIPE_BR
    jne .check_stair
.draw_pipe_body:
    jmp drawtile_pipe_body

.check_stair:
    cmp al, TILE_STAIR
    jne .check_coin
    jmp drawtile_stair

.check_coin:
    cmp al, TILE_COIN
    jne .check_flagpole
    jmp drawtile_coin

.check_flagpole:
    cmp al, TILE_FLAGPOLE
    jne .unknown_tile
    jmp drawtile_flagpole

.unknown_tile:
    jmp drawtile_exit
drawtile_ground:
    ; Top 4px grass strip
    push bx
    push cx
    push TILE_SIZE
    push 4
    push COLOR_GROUND_TOP
    call FillRect
    ; Bottom 12px brown dirt
    mov ax, cx
    add ax, 4
    push bx
    push ax
    push TILE_SIZE
    push 12
    push COLOR_GROUND_DIRT
    call FillRect
    jmp drawtile_exit

drawtile_brick:
    ; Outer dark outline
    push bx
    push cx
    push TILE_SIZE
    push TILE_SIZE
    push COLOR_BLACK
    call FillRect
    ; Inner brick face (14x14)
    mov ax, bx
    inc ax
    push ax
    mov ax, cx
    inc ax
    push ax
    push 14
    push 14
    push COLOR_BRICK
    call FillRect
    ; Horizontal mortar line across middle
    mov ax, cx
    add ax, 7
    push bx
    push ax
    push TILE_SIZE
    push 1
    push COLOR_BLACK
    call FillRect
    jmp drawtile_exit

drawtile_qblock:
    ; Outer black border
    push bx
    push cx
    push TILE_SIZE
    push TILE_SIZE
    push COLOR_BLACK
    call FillRect
    ; Inner yellow block (14x14)
    mov ax, bx
    inc ax
    push ax
    mov ax, cx
    inc ax
    push ax
    push 14
    push 14
    push COLOR_QBLOCK
    call FillRect
    ; Simple '?' emblem in center (white)
    mov ax, bx
    add ax, 6
    push ax
    mov ax, cx
    add ax, 4
    push ax
    push 4
    push 5
    push COLOR_HUD_TEXT
    call FillRect
    mov ax, bx
    add ax, 7
    push ax
    mov ax, cx
    add ax, 10
    push ax
    push 2
    push 2
    push COLOR_HUD_TEXT
    call FillRect
    jmp drawtile_exit

drawtile_empty:
    ; Outer black border
    push bx
    push cx
    push TILE_SIZE
    push TILE_SIZE
    push COLOR_BLACK
    call FillRect
    ; Inner muted empty block (14x14)
    mov ax, bx
    inc ax
    push ax
    mov ax, cx
    inc ax
    push ax
    push 14
    push 14
    push COLOR_EMPTY_BLOCK
    call FillRect
drawtile_mid_exit:
    jmp drawtile_exit

drawtile_pipe_top:
    ; Dark green base
    push bx
    push cx
    push TILE_SIZE
    push TILE_SIZE
    push COLOR_PIPE_DARK
    call FillRect
    ; Bright green highlight rim
    mov ax, bx
    inc ax
    push ax
    mov ax, cx
    inc ax
    push ax
    push 14
    push 14
    push COLOR_PIPE_LIGHT
    call FillRect
    jmp drawtile_exit

drawtile_pipe_body:
    ; Narrower pipe shaft (inset by 1px)
    mov ax, bx
    inc ax
    push ax
    push cx
    push 14
    push TILE_SIZE
    push COLOR_PIPE_DARK
    call FillRect
    mov ax, bx
    add ax, 2
    push ax
    push cx
    push 12
    push TILE_SIZE
    push COLOR_PIPE_LIGHT
    call FillRect
    jmp drawtile_exit

drawtile_stair:
    ; Outer black border
    push bx
    push cx
    push TILE_SIZE
    push TILE_SIZE
    push COLOR_BLACK
    call FillRect
    ; Inner tan stair block (14x14)
    mov ax, bx
    inc ax
    push ax
    mov ax, cx
    inc ax
    push ax
    push 14
    push 14
    push COLOR_STAIR
    call FillRect
    jmp drawtile_exit

drawtile_coin:
    ; Centered 8x12 gold coin oval
    mov ax, bx
    add ax, 4
    push ax
    mov ax, cx
    add ax, 2
    push ax
    push 8
    push 12
    push COLOR_COIN
    call FillRect
    jmp drawtile_exit

drawtile_flagpole:
    ; Centered 4x16 green vertical pole
    mov ax, bx
    add ax, 6
    push ax
    push cx
    push 4
    push TILE_SIZE
    push COLOR_FLAG
    call FillRect

drawtile_exit:
    pop cx
    pop bx
    pop ax
    pop bp
    ret 6

; Procedure: DrawMap
; Purpose:   Draws a visible 20-column by 12-row window of level_map_work
;            starting at tile column start_col (0..40). Row 0 is skipped (HUD).
; Inputs:    Stack parameters:
;              [bp+4] = start_col (first visible tile column, 0..40)
; Outputs:   Renders visible map tiles to screen
; Registers: Preserves ALL (cleans 2 bytes from stack)
DrawMap:
    push bp
    mov bp, sp
    push ax
    push bx
    push cx
    push dx
    push si
    push di

    ; Draw black HUD bar across row 0 (y = 0..15)
    push 0
    push 0
    push SCREEN_WIDTH
    push HUD_HEIGHT
    push COLOR_BLACK
    call FillRect

    ; Clamp start_col so start_col + 20 <= 60
    mov di, [bp+4]                  ; DI = start_col
    cmp di, LEVEL_WIDTH_TILES - GRID_COLS
    jbe drawmap_start_ok
    mov di, LEVEL_WIDTH_TILES - GRID_COLS

drawmap_start_ok:
    mov dx, 1                       ; DX = current row (1..11; row 0 is HUD)

drawmap_row_loop:
    ; Calculate row base offset: row * 60 = (row << 6) - (row << 2)
    mov si, dx
    shl si, 6                       ; SI = row * 64
    mov ax, dx
    shl ax, 2                       ; AX = row * 4
    sub si, ax                      ; SI = row * 60
    add si, di                      ; SI = row * 60 + start_col

    xor cx, cx                      ; CX = visible screen column (0..19)

drawmap_col_loop:
    ; Calculate screen_x = visible_col * 16
    mov ax, cx
    shl ax, 4
    push ax                         ; Param 1: screen_x

    ; Calculate screen_y = row * 16
    mov ax, dx
    shl ax, 4
    push ax                         ; Param 2: screen_y

    ; Fetch tile code from working map
    xor ah, ah
    mov al, [level_map_work + si]
    push ax                         ; Param 3: tile_code
    call DrawTile

    inc si                          ; Next map column
    inc cx                          ; Next screen column
    cmp cx, GRID_COLS               ; Drawn all 20 visible columns?
    jb drawmap_col_loop

    inc dx                          ; Next row
    cmp dx, GRID_ROWS               ; Drawn rows 1..11?
    jb drawmap_row_loop

    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    pop bp
    ret 2
; GAME DATA & VARIABLES
; ==============================================================================
; MODULE 4 (PART B): SPRITE RENDERING ENGINE
; Author: Amna (Phase 2 - Step 2)
; ==============================================================================

; Procedure: DrawSprite
; Purpose:   Renders a 16x16 or 16x32 sprite at signed screen coordinates (x, y)
;            with 00h transparency, horizontal mirroring, invulnerability blink,
;            and strict VGA 0A000h boundary clipping.
; Inputs:    Stack parameters:
;              [bp+10] = x (signed screen X coordinate)
;              [bp+8]  = y (signed screen Y coordinate)
;              [bp+6]  = address (offset of sprite bitmap in CS/DS)
;              [bp+4]  = flags (bit 0: flip_h, bit 1: tall 16x32, bit 2: blink)
; Outputs:   Writes non-transparent sprite pixels to VGA segment 0A000h
; Registers: Preserves ALL (cleans 8 bytes from stack)
DrawSprite:
    push bp
    mov bp, sp
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    push ds
    push es

    ; Ensure DS = CS (.COM single segment) and ES = VGA_SEGMENT (0A000h)
    mov ax, cs
    mov ds, ax
    mov es, [render_target_seg]

    mov dx, [bp+4]                  ; DX = flags

    ; 1. Blink Effect: If SPR_FLAG_BLINK is set, skip drawing on odd timer ticks
    test dx, SPR_FLAG_BLINK
    jz drawsprite_check_height
    test byte [mario_invuln_timer], 01h
    jnz drawsprite_early_exit         ; Alternate-frame skip for 2s invulnerability

drawsprite_check_height:
    ; 2. Determine sprite height (16 or 32 rows)
    mov cx, SPRITE_H_SMALL          ; Default height = 16
    test dx, SPR_FLAG_TALL
    jz drawsprite_check_bounds
    mov cx, SPRITE_H_SUPER          ; Tall sprite height = 32

drawsprite_check_bounds:
    ; 3. Quick trivial-rejection bounds check (completely off-screen)
    mov ax, [bp+10]                 ; AX = start_x (signed)
    cmp ax, SCREEN_WIDTH
    jge drawsprite_early_exit            ; Completely off right edge (x >= 320)
    cmp ax, -SPRITE_W
    jle drawsprite_early_exit          ; Completely off left edge (x <= -16)

    mov bx, [bp+8]                  ; BX = start_y (signed)
    cmp bx, SCREEN_HEIGHT
    jge drawsprite_early_exit           ; Completely off bottom edge (y >= 200)
    mov di, cx
    neg di                          ; DI = -height (-16 or -32)
    cmp bx, di
    jle drawsprite_early_exit            ; Completely off top edge (y <= -height)

    ; Initialize row loop counters
    mov si, [bp+6]                  ; SI = pointer to current row in sprite bitmap
    ; BX = current screen_y (starts at [bp+8])
    ; CX = remaining rows to process (16 or 32)
    jmp drawsprite_row_loop         ; Jump over trampoline into loop
drawsprite_early_exit:
    jmp drawsprite_exit

drawsprite_row_loop:
    ; Vertical edge clipping for current row
    cmp bx, 0
    jl drawsprite_next_row          ; Row is above top of screen (y < 0), skip
    cmp bx, SCREEN_HEIGHT
    jge drawsprite_early_exit    ; Reached bottom of screen (y >= 200), done

    ; Compute VGA row base offset: DI = (y * 320) = (y << 8) + (y << 6)
    mov di, bx
    shl di, 8                       ; DI = y * 256
    mov ax, bx
    shl ax, 6                       ; AX = y * 64
    add di, ax                      ; DI = y * 320

    push cx                         ; Save outer row counter
    push bx                         ; Save current screen_y

    mov bx, [bp+10]                 ; BX = current screen_x (starts at start_x)
    xor cx, cx                      ; CX = column index (0..15)

drawsprite_col_loop:
    ; Horizontal edge clipping for current pixel
    cmp bx, 0
    jl drawsprite_next_col          ; Pixel is left of screen (x < 0), skip
    cmp bx, SCREEN_WIDTH
    jge drawsprite_row_done         ; Past right edge (x >= 320), finish row early

    ; Fetch pixel color (normal vs horizontally flipped)
    push bx                         ; Temporarily free BX for source indexing
    mov bx, cx                      ; BX = col (0..15)
    test word [bp+4], SPR_FLAG_FLIP_H
    jz drawsprite_read_pixel
    mov bx, 15
    sub bx, cx                      ; Mirror index: 15 - col

drawsprite_read_pixel:
    mov al, [si + bx]               ; AL = sprite pixel color
    pop bx                          ; Restore screen_x

    ; Skip transparent pixels (color 00h)
    cmp al, COLOR_TRANSPARENT
    je drawsprite_next_col

    ; Write pixel to VGA memory at ES:[DI + screen_x]
    push di
    add di, bx                      ; DI = y * 320 + screen_x
    mov [es:di], al
    pop di

drawsprite_next_col:
    inc bx                          ; screen_x++
    inc cx                          ; col++
    cmp cx, SPRITE_W
    jb drawsprite_col_loop

drawsprite_row_done:
    pop bx                          ; Restore current screen_y
    pop cx                          ; Restore outer row counter

drawsprite_next_row:
    add si, SPRITE_W                ; Advance bitmap pointer by 16 bytes (next row)
    inc bx                          ; screen_y++
    dec cx                          ; rows_remaining--
    jnz drawsprite_row_loop

drawsprite_exit:
    pop es
    pop ds
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    pop bp
    ret 8

; ==============================================================================
; MODULE 5 & MODULE 6: FRAME BUFFER & SCROLLING CAMERA
; Author: Rayyan (Phase 2 - Step 3)
; ==============================================================================

; Frame Buffer & Sprite Constants
FRAME_BUFFER_BYTES  equ 64000       ; 320 * 200 bytes for full Mode 13h screen
FRAME_BUFFER_WORDS  equ 32000       ; 64,000 / 2 words for REP STOSW / REP MOVSW
FRAME_BUFFER_PARAS  equ 4000        ; 64,000 / 16 paragraphs for DOS INT 21h alloc
VISIBLE_DRAW_COLS   equ 21          ; 20 visible columns + 1 partial edge column


; Procedure: InitFrameBuffer
; Purpose:   Allocates a secondary 64,000-byte (4,000-paragraph) memory segment
;            above the .COM program for flicker-free off-screen rendering.
;            Falls back to CS + 1000h if DOS MCB covers all conventional memory.
; Inputs:    None
; Outputs:   Sets [frame_buffer_seg] and [render_target_seg]
; Registers: Preserves ALL
InitFrameBuffer:
    push ax
    push bx

    ; Shrink .COM memory block to 64 KB (1000h paragraphs) so DOS can allocate above it
    mov ax, cs
    mov es, ax
    mov ah, 4Ah                     ; DOS Modify Memory Block
    mov bx, 1000h                   ; Keep 64 KB for .COM code, data, and stack
    int 21h

    ; Request 4,000 paragraphs (64,000 bytes) from DOS
    mov ah, 48h                     ; DOS Allocate Memory Block
    mov bx, FRAME_BUFFER_PARAS
    int 21h
    jnc initfb_store_seg            ; Carry clear = AX holds allocated segment

    ; Fallback: Use next 64 KB segment immediately above .COM segment (CS + 1000h)
    mov ax, cs
    add ax, 1000h

initfb_store_seg:
    mov [frame_buffer_seg], ax
    mov [render_target_seg], ax     ; Direct all drawing primitives to off-screen buffer

    pop bx
    pop ax
    ret

; Procedure: ClearFrameBuffer
; Purpose:   Fills the entire 64,000-byte off-screen frame buffer with a single
;            background color using fast word string operations (REP STOSW).
; Inputs:    Stack parameters:
;              [bp+4] = fill color (0..255)
; Outputs:   Writes 32,000 words (64,000 bytes) to [frame_buffer_seg]
; Registers: Preserves ALL (cleans 2 bytes from stack)
ClearFrameBuffer:
    push bp
    mov bp, sp
    push ax
    push cx
    push di
    push es

    mov es, [frame_buffer_seg]      ; Target off-screen frame buffer segment
    xor di, di                      ; Start at offset 0000h
    cld                             ; Forward direction

    mov al, [bp+4]                  ; AL = background color byte
    mov ah, al                      ; AX = two identical color bytes for word fill
    mov cx, FRAME_BUFFER_WORDS      ; 32,000 words = 64,000 bytes
    rep stosw                       ; Clear entire off-screen buffer in one block fill

    pop es
    pop di
    pop cx
    pop ax
    pop bp
    ret 2

; Procedure: FlipFrameBuffer
; Purpose:   Copies the completed 64,000-byte off-screen frame buffer into VGA
;            video memory (0A000h) in one fast block transfer (REP MOVSW).
; Inputs:    None
; Outputs:   Updates VGA screen (0A000h:0000h..F9FFh) without flicker
; Registers: Preserves ALL
FlipFrameBuffer:
    push ax
    push cx
    push si
    push di
    push ds
    push es

    mov ax, VGA_SEGMENT
    mov es, ax                      ; Destination: VGA Mode 13h video memory (0A000h)
    mov ds, [cs:frame_buffer_seg]   ; Source: off-screen frame buffer segment

    xor si, si                      ; Source offset = 0
    xor di, di                      ; Destination offset = 0
    cld                             ; Forward direction
    mov cx, FRAME_BUFFER_WORDS      ; 32,000 words = 64,000 bytes
    rep movsw                       ; Blit entire buffer to VGA memory

    pop es
    pop ds
    pop di
    pop si
    pop cx
    pop ax
    ret

; Procedure: UpdateCamera
; Purpose:   Updates camera_x according to Section 5.3 scrolling rules:
;            - Follows Mario right once screen_x > 160
;            - Never scrolls left (camera_x only increases)
;            - Clamps camera_x at MAX_CAMERA_X (640 for 60-tile level)
;            - Enforces invisible left wall at world_x >= camera_x and right level edge
; Inputs:    Reads/updates [mario_world_x], [mario_vx], and [camera_x]
; Outputs:   Updated [camera_x] and clamped [mario_world_x]
; Registers: Preserves ALL
UpdateCamera:
    push ax
    push bx

    ; Extract whole-pixel world X from 12.4 fixed-point mario_world_x
    mov ax, [mario_world_x]
    sar ax, 4                       ; AX = mario_world_px (signed)
    mov bx, [camera_x]              ; BX = current camera_x (0..640)

    ; 1. Compute screen_x = mario_world_px - camera_x
    sub ax, bx                      ; AX = screen_x (signed)

    ; 2. If screen_x > 160 (CAMERA_MID_X), compute new_camera = mario_world_px - 160
    cmp ax, CAMERA_MID_X
    jle updatecam_check_walls

    mov ax, [mario_world_x]
    sar ax, 4                       ; AX = mario_world_px
    sub ax, CAMERA_MID_X            ; AX = candidate new_camera

    ; 3. Clamp new_camera <= MAX_CAMERA_X (640)
    cmp ax, MAX_CAMERA_X
    jbe updatecam_check_monotonic
    mov ax, MAX_CAMERA_X

updatecam_check_monotonic:
    ; 4. Never decrease camera_x: camera_x = max(camera_x, new_camera)
    cmp ax, bx
    jbe updatecam_check_walls
    mov [camera_x], ax
    mov bx, ax                      ; BX = updated camera_x

updatecam_check_walls:
    ; 5. Left edge invisible wall: if mario_world_px < camera_x, clamp to camera_x
    mov ax, [mario_world_x]
    sar ax, 4                       ; AX = mario_world_px (signed)
    cmp ax, bx
    jge updatecam_check_right_end

    mov ax, bx
    shl ax, 4                       ; Convert camera_x whole pixels to 12.4 fixed-point
    mov [mario_world_x], ax
    mov word [mario_vx], 0          ; Stop horizontal velocity against left edge
    jmp updatecam_done

updatecam_check_right_end:
    ; 6. Right end of level: prevent Mario from walking past LEVEL_WIDTH_PX - 16 (944)
    cmp ax, LEVEL_WIDTH_PX - TILE_SIZE
    jbe updatecam_done

    mov ax, ((LEVEL_WIDTH_PX - TILE_SIZE) << 4) & 0FFFFh
    mov [mario_world_x], ax
    mov word [mario_vx], 0

updatecam_done:
    pop bx
    pop ax
    ret

; Procedure: WorldToScreenX
; Purpose:   Translates a whole-pixel world X coordinate to a signed screen X
;            coordinate (screen_x = world_x - camera_x) and checks visibility.
; Inputs:    Stack parameters:
;              [bp+4] = world_x (whole pixels)
; Outputs:   AX = signed screen_x; CF = 0 if visible (-16 < screen_x < 320), CF = 1 if culled
; Registers: Modifies AX and FLAGS; preserves all other registers (cleans 2 bytes)
WorldToScreenX:
    push bp
    mov bp, sp

    mov ax, [bp+4]                  ; AX = world_x
    sub ax, [camera_x]              ; AX = screen_x = world_x - camera_x

    ; Check visibility range: -16 < screen_x < 320
    cmp ax, -TILE_SIZE
    jle worldtoscreen_hidden
    cmp ax, SCREEN_WIDTH
    jge worldtoscreen_hidden

    clc                             ; Visible on screen
    jmp worldtoscreen_exit

worldtoscreen_hidden:
    stc                             ; Off-screen (culled)

worldtoscreen_exit:
    pop bp
    ret 2

; Procedure: DrawScrolledMap
; Purpose:   Renders the 20 visible tile columns plus 1 partial edge column with
;            pixel-level horizontal scrolling:
;              first_col = camera_x >> 4
;              pixel_offset = camera_x & 0Fh
;            Clips left and right edge columns cleanly so tiles never wrap.
; Inputs:    Reads [camera_x] and [level_map_work]
; Outputs:   Draws visible scrolled tiles into [render_target_seg]
; Registers: Preserves ALL
DrawScrolledMap:
    push ax
    push bx
    push cx
    push dx
    push si
    push di

    mov ax, [camera_x]              ; AX = camera_x (0..640)
    mov di, ax
    shr di, 4                       ; DI = first_col = camera_x / 16
    and ax, 000Fh                   ; AX = fine_scroll_x = camera_x mod 16 (0..15)
    mov [scroll_fine_x], ax         ; Save fine pixel offset

    mov dx, 1                       ; DX = map row (1..11; row 0 is HUD)

scrolledmap_row_loop:
    ; Compute row base offset: row * 60 = (row << 6) - (row << 2)
    mov si, dx
    shl si, 6                       ; SI = row * 64
    mov ax, dx
    shl ax, 2                       ; AX = row * 4
    sub si, ax                      ; SI = row * 60
    add si, di                      ; SI = row * 60 + first_col

    xor cx, cx                      ; CX = screen column counter (0..20)
    mov bx, [scroll_fine_x]
    neg bx                          ; BX = screen_x = -(camera_x mod 16) (-15..0)

scrolledmap_col_loop:
    ; Stop if map column reaches or exceeds LEVEL_WIDTH_TILES (60)
    mov ax, di
    add ax, cx
    cmp ax, LEVEL_WIDTH_TILES
    jae scrolledmap_next_row

    ; Stop if screen_x >= SCREEN_WIDTH (320)
    cmp bx, SCREEN_WIDTH
    jge scrolledmap_next_row

    ; Fetch tile code from working map
    xor ah, ah
    mov al, [level_map_work + si]

    ; Skip drawing sky tiles since ClearFrameBuffer already filled sky blue
    cmp al, TILE_SKY
    je scrolledmap_advance_col

    ; If tile is partially off left edge (screen_x < 0) or right edge (screen_x > 304),
    ; draw clipped columns safely; otherwise draw full 16x16 tile via DrawTile
    cmp bx, 0
    jl scrolledmap_clipped_tile
    cmp bx, SCREEN_WIDTH - TILE_SIZE
    jg scrolledmap_clipped_tile

    ; Full on-screen tile (0 <= screen_x <= 304)
    push bx                         ; screen_x
    mov ax, dx
    shl ax, 4
    push ax                         ; screen_y = row * 16
    xor ah, ah
    mov al, [level_map_work + si]
    push ax                         ; tile_code
    call DrawTile
    jmp scrolledmap_advance_col

scrolledmap_clipped_tile:
    ; Clipped edge tile: draw only visible horizontal slice [clip_x, clip_w]
    push bx                         ; screen_x (may be -15..-1 or 305..319)
    mov ax, dx
    shl ax, 4
    push ax                         ; screen_y = row * 16
    xor ah, ah
    mov al, [level_map_work + si]
    push ax                         ; tile_code
    call DrawClippedEdgeTile

scrolledmap_advance_col:
    inc si                          ; Next map column
    inc cx                          ; Next screen column index
    add bx, TILE_SIZE               ; screen_x += 16
    cmp cx, VISIBLE_DRAW_COLS       ; Process up to 21 columns (20 + 1 partial)
    jb scrolledmap_col_loop

scrolledmap_next_row:
    inc dx                          ; Next row
    cmp dx, GRID_ROWS               ; Rows 1..11
    jb scrolledmap_row_loop

    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; Procedure: DrawClippedEdgeTile
; Purpose:   Safely renders a tile that straddles the left (x < 0) or right
;            (x + 16 > 320) screen boundary without writing out of bounds.
; Inputs:    Stack parameters:
;              [bp+8] = screen_x (signed)
;              [bp+6] = screen_y (0..176)
;              [bp+4] = tile_code
; Outputs:   Draws visible clipped slice of tile into [render_target_seg]
; Registers: Preserves ALL (cleans 6 bytes from stack)
DrawClippedEdgeTile:
    push bp
    mov bp, sp
    push ax
    push bx
    push cx
    push dx

    mov bx, [bp+8]                  ; BX = screen_x (signed)
    mov cx, TILE_SIZE               ; CX = visible width (starts at 16)

    ; Clip left edge if screen_x < 0
    cmp bx, 0
    jge clipedge_check_right
    add cx, bx                      ; visible_width = 16 + screen_x (since bx < 0)
    xor bx, bx                      ; clamped screen_x = 0

clipedge_check_right:
    ; Clip right edge if bx + cx > SCREEN_WIDTH (320)
    mov ax, bx
    add ax, cx
    cmp ax, SCREEN_WIDTH
    jle clipedge_select_color
    mov cx, SCREEN_WIDTH
    sub cx, bx                      ; visible_width = 320 - bx

clipedge_select_color:
    cmp cx, 0
    jle clipedge_exit               ; Nothing visible

    ; Pick representative tile color for clean edge slice
    mov ax, [bp+4]                  ; AL = tile_code
    mov dl, COLOR_BRICK
    cmp al, TILE_GROUND
    jne clipedge_not_ground
    mov dl, COLOR_GROUND_DIRT
    jmp clipedge_draw
clipedge_not_ground:
    cmp al, TILE_QBLOCK_COIN
    je clipedge_qblock
    cmp al, TILE_QBLOCK_MUSH
    jne clipedge_not_qblock
clipedge_qblock:
    mov dl, COLOR_QBLOCK
    jmp clipedge_draw
clipedge_not_qblock:
    cmp al, TILE_EMPTY_BLOCK
    jne clipedge_not_empty
    mov dl, COLOR_EMPTY_BLOCK
    jmp clipedge_draw
clipedge_not_empty:
    cmp al, TILE_PIPE_TL
    je clipedge_pipe
    cmp al, TILE_PIPE_TR
    je clipedge_pipe
    cmp al, TILE_PIPE_BL
    je clipedge_pipe
    cmp al, TILE_PIPE_BR
    jne clipedge_not_pipe
clipedge_pipe:
    mov dl, COLOR_PIPE_LIGHT
    jmp clipedge_draw
clipedge_not_pipe:
    cmp al, TILE_STAIR
    jne clipedge_not_stair
    mov dl, COLOR_STAIR
    jmp clipedge_draw
clipedge_not_stair:
    cmp al, TILE_COIN
    jne clipedge_not_coin
    mov dl, COLOR_COIN
    jmp clipedge_draw
clipedge_not_coin:
    cmp al, TILE_FLAGPOLE
    jne clipedge_draw
    mov dl, COLOR_FLAG

clipedge_draw:
    push bx                         ; clamped x
    push word [bp+6]                ; y
    push cx                         ; clipped width
    push TILE_SIZE                  ; height = 16
    xor dh, dh
    push dx                         ; color
    call FillRect

clipedge_exit:
    pop dx
    pop cx
    pop bx
    pop ax
    pop bp
    ret 6
; Placed at the end of the program to prevent execution as instructions.


; ==============================================================================
; MODULE 5: CUSTOM KEYBOARD INTERRUPT HANDLER (INT 09h)
; Author: Amna (Phase 3 - Step 1)
; Course Alignment: Week 14 (Hooking an Interrupt, Hardware Interrupts, I/O Ports)
; ==============================================================================

; Hardware I/O Ports & PIC Constants
KBD_DATA_PORT       equ 60h         ; 8042 Keyboard Controller Scan Code Port
PIC_CMD_PORT        equ 20h         ; 8259A Master PIC Command Port
PIC_EOI             equ 20h         ; Non-Specific End-Of-Interrupt (EOI) command
SCAN_EXTENDED_E0    equ 0E0h        ; Extended scan code prefix (Arrow keys, etc.)
SCAN_RELEASE_MASK   equ 80h         ; Bit 7 = 1 indicates key release (Break code)
SCAN_CODE_MASK      equ 7Fh         ; Lower 7 bits = base scan code (0..127)

; Procedure: HookKeyboardISR
; Purpose:   Saves the original BIOS INT 09h interrupt vector using DOS service
;            INT 21h / AH=35h and installs our custom KeyboardISR via AH=25h.
; Inputs:    None
; Outputs:   old_int09_offset and old_int09_segment populated; IVT updated
; Registers: Preserves ALL
HookKeyboardISR:
    push ax
    push bx
    push dx
    push ds
    push es

    mov ax, cs
    mov ds, ax                      ; Ensure DS = CS (.COM single segment)

    ; 1. Get existing INT 09h vector (ES:BX = current handler address)
    mov ah, 35h                     ; DOS Get Interrupt Vector
    mov al, 09h                     ; IRQ1 Keyboard Hardware Interrupt
    int 21h
    mov [old_int09_offset], bx
    mov [old_int09_segment], es

    ; 2. Install custom INT 09h vector (DS:DX = KeyboardISR)
    cli                             ; Disable interrupts while modifying IVT
    mov dx, KeyboardISR
    mov ah, 25h                     ; DOS Set Interrupt Vector
    mov al, 09h
    int 21h
    sti                             ; Re-enable hardware interrupts

    pop es
    pop ds
    pop dx
    pop bx
    pop ax
    ret

; Procedure: UnhookKeyboardISR
; Purpose:   Restores the original BIOS INT 09h interrupt vector before program exit.
; Inputs:    None
; Outputs:   Original INT 09h vector restored in IVT
; Registers: Preserves ALL
UnhookKeyboardISR:
    push ax
    push dx
    push ds

    ; Guard check: only restore if vector was actually hooked
    cmp word [old_int09_segment], 0
    je .unhook_done

    cli                             ; Disable interrupts during IVT restoration
    mov dx, [cs:old_int09_offset]
    mov ds, [cs:old_int09_segment]
    mov ah, 25h                     ; DOS Set Interrupt Vector
    mov al, 09h
    int 21h
    sti

.unhook_done:
    pop ds
    pop dx
    pop ax
    ret

; Interrupt Service Routine: KeyboardISR
; Purpose:   Hardware IRQ1 handler for INT 09h. Reads raw make/break scan codes
;            from Port 60h, filters E0h extended prefixes, updates the 128-byte
;            key_states array for multi-key rollover, acknowledges PIC (EOI),
;            and returns via IRET.
; Inputs:    Hardware interrupt from keyboard controller (Port 60h)
; Outputs:   Updates [cs:key_states + scan_code] (1 = pressed, 0 = released)
; Registers: Preserves ALL (critical for asynchronous hardware interrupts)
KeyboardISR:
    push ax
    push bx
    push ds

    ; Hardware interrupts can fire when DS points to video memory (0A000h) or DOS
    mov ax, cs
    mov ds, ax                      ; Point DS to our .COM code/data segment

    ; 1. Read raw scan code directly from keyboard I/O port 60h
    in al, KBD_DATA_PORT

    ; 2. Track extended prefix byte (E0h) so AT/DOSBox fake shifts (E0 2A / E0 AA)
    ;    emitted around arrow keys when NumLock is on do not toggle KEY_LSHIFT
    cmp al, SCAN_EXTENDED_E0
    jne .check_e0_fake_shift
    mov byte [kbd_e0_prefix], 1
    jmp .send_eoi

.check_e0_fake_shift:
    ; 3. Separate make/break flag (bit 7) from 7-bit scan code index
    mov bl, al
    and bl, SCAN_CODE_MASK          ; BL = base scan code (0..127)
    xor bh, bh                      ; BX = 16-bit index into key_states

    cmp byte [kbd_e0_prefix], 1
    jne .check_make_break
    mov byte [kbd_e0_prefix], 0
    cmp bl, KEY_LSHIFT              ; Ignore E0 2Ah / E0 AAh fake Left Shift
    je .send_eoi
    cmp bl, 36h                     ; Ignore E0 36h / E0 B6h fake Right Shift
    je .send_eoi

.check_make_break:
    test al, SCAN_RELEASE_MASK      ; Check Bit 7 (1 = Break/Release, 0 = Make/Press)
    jnz .key_released

.key_pressed:
    mov byte [key_states + bx], 1   ; Mark key as currently held down
    jmp .send_eoi

.key_released:
    mov byte [key_states + bx], 0   ; Mark key as released

.send_eoi:
    ; 4. Send End-Of-Interrupt (EOI) signal to 8259A PIC (Port 20h)
    mov al, PIC_EOI
    out PIC_CMD_PORT, al

    pop ds
    pop bx
    pop ax
    iret                            ; Interrupt return (restores IP, CS, and FLAGS)

;Hero (Mario) Data Structure
mario_world_x  dw  0200h       ; World X position (12.4 fixed-point, 32px start)
mario_world_y  dw  0900h       ; World Y position (12.4 fixed-point, standing on row 9)
mario_vx       dw  0000h       ; Horizontal velocity (12.4 fixed-point)
mario_vy       dw  0000h       ; Vertical velocity (12.4 fixed-point)
mario_hp       db  HP_SMALL    ; Current health points (1 = Small, 2 = Super)
mario_form     db  0           ; 0 = Small Mario, 1 = Super Mario
mario_on_ground  db  0           ; 1 = Standing on solid floor, 0 = Airborne
mario_invuln_timer db  0           ; Invulnerability tick counter
mario_stomp_chain  db  0           ; Consecutive enemy stomp counter

;Game & Environment State 
; Game State Constants
STATE_TITLE         equ 0
STATE_PLAYING       equ 1
STATE_PAUSED        equ 2
STATE_LIFE_LOST     equ 3
STATE_FLAGPOLE      equ 4
STATE_LEVEL_CLEAR   equ 5
STATE_GAME_OVER     equ 6

; Additional State & Animation Variables
game_state          db STATE_TITLE
state_timer         dw 0
pause_debounce      db 0
mario_anim_frame    db 0
mario_anim_timer    db 0
mario_facing        db 0        ; 0 = Right, 1 = Left
flagpole_y          dw 0        ; Current Y of sliding flag/Mario on pole
level_clear_bonus      dd 0        ; Accumulated time bonus during tally
level_clear_time_saved dw 0        ; Remaining time snapshot before tally drain
frame_counter       dw 0
mario_dead          db 0
timer_subframes     db 0
lives       db  START_LIVES ; Remaining lives
coins       db  0           ; Accumulated coins (0-99)
level_time  dw  START_TIME  ; Time remaining in seconds
score_low   dw  0000h       ; Lower 16 bits of 32-bit score
score_high  dw  0000h       ; Upper 16 bits of 32-bit score
camera_x    dw  0000h       ; Camera horizontal pixel offset (0-640)
;Module 5 & 6: Frame Buffer & Camera Variables
frame_buffer_seg    dw  0A000h      ; Allocated off-screen 64,000-byte segment
render_target_seg   dw  0A000h      ; Active draw target (off-screen buffer)
scroll_fine_x       dw  0000h       ; Fine horizontal scroll offset (camera_x mod 16)

;Keyboard Input Table 
key_states          times 128 db 0  ;128-byte lookup array (1=pressed,0=released)
kbd_e0_prefix       db  0           ;1 = previous scan byte was E0h extended prefix
old_int09_offset    dw  0000h
old_int09_segment   dw  0000h
;Module 2 Palette Verification Data
palette_test_table:
    db COLOR_SKY,        COLOR_GROUND_TOP, COLOR_GROUND_DIRT, COLOR_BRICK
    db COLOR_QBLOCK,     COLOR_EMPTY_BLOCK,COLOR_PIPE_LIGHT,  COLOR_COIN
    db COLOR_MARIO_RED,  COLOR_MARIO_BLUE, COLOR_MARIO_SKIN,  COLOR_GOOMBA
    db COLOR_KOOPA,      COLOR_STAIR,      COLOR_FLAG,        COLOR_HUD_TEXT

; ==============================================================================
; MODULE 3: LEVEL MAP DATA (60 Columns x 12 Rows = 720 Bytes)
; Tile Codes: 0=Sky, 1=Ground, 2=Brick, 3=?Coin, 4=?Mushroom, 5=Empty,
;             6=PipeTL, 7=PipeTR, 8=PipeBL, 9=PipeBR, 10=Stair, 11=Coin, 12=Flag
; ==============================================================================
level_map_orig:
    ; Row 0: Reserved for HUD (16px top strip)
    db 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0
    ; Row 1: Upper sky
    db 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0
    ; Row 2: Flagpole top (col 56, row 2)
    db 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,12,0,0,0
    ; Row 3: High ?-block (col 15) + Flagpole
    db 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,3,0,0,0,0, 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,12,0,0,0
    ; Row 4: Flagpole
    db 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,12,0,0,0
    ; Row 5: Free coins above pits (cols 21-24 & 39-41) + Flagpole
    db 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0, 0,11,11,11,11,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,11, 11,11,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,12,0,0,0
    ; Row 6: Early Mushroom ?-block (col 8), Brick/Coin Group 1 (cols 13-17), Group 2 (cols 30-32, 44-46), Top Stair (col 52) + Flagpole
    db 0,0,0,0,0,0,0,0,4,0, 0,0,0,2,3,2,3,2,0,0, 0,0,0,0,0,0,0,0,0,0, 2,4,2,0,0,0,0,0,0,0, 0,0,0,0,2,2,2,0,0,0, 0,0,10,0,0,0,12,0,0,0
    ; Row 7: 3-tile Pipe Top (cols 35-36), Stair step 3 (cols 51-52) + Flagpole
    db 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,6,7,0,0,0, 0,0,0,0,0,0,0,0,0,0, 0,10,10,0,0,0,12,0,0,0
    ; Row 8: 2-tile Pipe Top (cols 27-28), Pipe 2 Body (cols 35-36), Free coins (cols 30-32), Stair step 2 (cols 50-52) + Flagpole bottom (row 8)
    db 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,6,7,0, 11,11,11,0,0,8,9,0,0,0, 0,0,0,0,0,0,0,0,0,0, 10,10,10,0,0,0,12,0,0,0
    ; Row 9: Ground surface level — Pipe 1 Body (cols 27-28), Pipe 2 Body (cols 35-36), Free coins (cols 45-46), Stair step 1 (cols 49-52), Flag base block (col 56)
    db 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,8,9,0, 0,0,0,0,0,8,9,0,0,0, 0,0,0,0,0,11,11,0,0,10, 10,10,10,0,0,0,10,0,0,0
    ; Row 10: Ground top layer (Pit 1 at cols 22-23, Pit 2 at cols 39-41)
    db 1,1,1,1,1,1,1,1,1,1, 1,1,1,1,1,1,1,1,1,1, 1,1,0,0,1,1,1,1,1,1, 1,1,1,1,1,1,1,1,1,0, 0,0,1,1,1,1,1,1,1,1, 1,1,1,1,1,1,1,1,1,1
    ; Row 11: Ground bottom layer (Pit 1 at cols 22-23, Pit 2 at cols 39-41)
    db 1,1,1,1,1,1,1,1,1,1, 1,1,1,1,1,1,1,1,1,1, 1,1,0,0,1,1,1,1,1,1, 1,1,1,1,1,1,1,1,1,0, 0,0,1,1,1,1,1,1,1,1, 1,1,1,1,1,1,1,1,1,1

; Working copy of the level map (modified during gameplay, restored by ResetMap)
level_map_work:
    times LEVEL_MAP_BYTES db 0

; ==============================================================================
; MODULE 4 (PART A): SPRITE BITMAPS & ASSET CREATION
; Author: Talia (Phase 2 - Step 1)
; ==============================================================================

SPRITE_W            equ 16          ; Standard sprite width in pixels
SPRITE_H_SMALL      equ 16          ; Small Mario, Enemies, & Items height
SPRITE_H_SUPER      equ 32          ; Super Mario height
; Sprite Rendering Flags (Bitmask for DrawSprite 'flags' parameter)
SPR_FLAG_FLIP_H     equ 01h         ; Bit 0: 1 = Flip horizontally (face left), 0 = Normal (face right)
SPR_FLAG_TALL       equ 02h         ; Bit 1: 1 = 16x32 Super Mario, 0 = 16x16 standard sprite
SPR_FLAG_BLINK      equ 04h         ; Bit 2: 1 = Invulnerability blink active (skips drawing if odd frame)
; ------------------------------------------------------------------------------
; 1. SMALL MARIO - STANDING (16x16 = 256 bytes)
; ------------------------------------------------------------------------------
spr_mario_small_stand:
    db 00h,00h,00h,00h,28h,28h,28h,28h,28h,00h,00h,00h,00h,00h,00h,00h ; Row 0: Hat top
    db 00h,00h,00h,28h,28h,28h,28h,28h,28h,28h,28h,28h,00h,00h,00h,00h ; Row 1: Hat brim
    db 00h,00h,00h,06h,06h,06h,59h,59h,06h,59h,00h,00h,00h,00h,00h,00h ; Row 2: Hair & eyes
    db 00h,00h,06h,59h,06h,59h,59h,59h,06h,59h,59h,59h,00h,00h,00h,00h ; Row 3: Face & nose
    db 00h,00h,06h,59h,06h,06h,59h,59h,59h,06h,59h,59h,59h,00h,00h,00h ; Row 4: Face
    db 00h,00h,06h,06h,59h,59h,59h,59h,06h,06h,06h,06h,00h,00h,00h,00h ; Row 5: Mustache
    db 00h,00h,00h,00h,59h,59h,59h,59h,59h,59h,59h,00h,00h,00h,00h,00h ; Row 6: Chin
    db 00h,00h,00h,28h,28h,20h,28h,28h,28h,20h,00h,00h,00h,00h,00h,00h ; Row 7: Shirt/straps
    db 00h,00h,28h,28h,28h,20h,28h,28h,20h,28h,28h,28h,00h,00h,00h,00h ; Row 8: Arms/chest
    db 00h,28h,28h,28h,28h,20h,20h,20h,20h,28h,28h,28h,28h,00h,00h,00h ; Row 9: Overalls top
    db 00h,59h,59h,28h,20h,2Ch,20h,20h,2Ch,20h,28h,59h,59h,00h,00h,00h ; Row 10: Hands & buttons
    db 00h,59h,59h,59h,20h,20h,20h,20h,20h,20h,59h,59h,59h,00h,00h,00h ; Row 11: Overalls waist
    db 00h,59h,59h,00h,20h,20h,20h,20h,20h,20h,00h,59h,59h,00h,00h,00h ; Row 12: Overalls hips
    db 00h,00h,00h,20h,20h,20h,00h,00h,20h,20h,20h,00h,00h,00h,00h,00h ; Row 13: Legs
    db 00h,00h,06h,06h,06h,00h,00h,00h,00h,06h,06h,06h,00h,00h,00h,00h ; Row 14: Boots top
    db 00h,06h,06h,06h,06h,00h,00h,00h,00h,06h,06h,06h,06h,00h,00h,00h ; Row 15: Boots sole

; ------------------------------------------------------------------------------
; 2. SMALL MARIO - RUNNING (16x16 = 256 bytes)
; ------------------------------------------------------------------------------
spr_mario_small_run:
    db 00h,00h,00h,00h,28h,28h,28h,28h,28h,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,28h,28h,28h,28h,28h,28h,28h,28h,28h,00h,00h,00h,00h
    db 00h,00h,00h,06h,06h,06h,59h,59h,06h,59h,00h,00h,00h,00h,00h,00h
    db 00h,00h,06h,59h,06h,59h,59h,59h,06h,59h,59h,59h,00h,00h,00h,00h
    db 00h,00h,06h,59h,06h,06h,59h,59h,59h,06h,59h,59h,59h,00h,00h,00h
    db 00h,00h,06h,06h,59h,59h,59h,59h,06h,06h,06h,06h,00h,00h,00h,00h
    db 00h,00h,00h,00h,59h,59h,59h,59h,59h,59h,59h,00h,00h,00h,00h,00h
    db 00h,00h,28h,28h,28h,20h,28h,28h,20h,28h,00h,00h,00h,00h,00h,00h
    db 00h,28h,28h,28h,28h,20h,20h,28h,20h,28h,28h,59h,59h,00h,00h,00h ; Forward arm swing
    db 59h,59h,28h,28h,20h,20h,2Ch,20h,20h,20h,28h,59h,59h,00h,00h,00h ; Back arm swing
    db 59h,59h,00h,20h,20h,20h,20h,20h,20h,20h,20h,00h,00h,00h,00h,00h
    db 00h,00h,20h,20h,20h,20h,20h,20h,20h,20h,20h,06h,00h,00h,00h,00h ; Stride apart
    db 00h,20h,20h,20h,00h,00h,00h,20h,20h,20h,06h,06h,00h,00h,00h,00h
    db 06h,20h,20h,00h,00h,00h,00h,00h,00h,00h,06h,06h,00h,00h,00h,00h
    db 06h,06h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 06h,06h,06h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h

; ------------------------------------------------------------------------------
; 3. SMALL MARIO - JUMPING (16x16 = 256 bytes)
; ------------------------------------------------------------------------------
spr_mario_small_jump:
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,59h,59h,59h,00h,00h ; Raised fist
    db 00h,00h,00h,00h,28h,28h,28h,28h,28h,00h,00h,28h,28h,28h,00h,00h ; Hat + raised arm
    db 00h,00h,00h,28h,28h,28h,28h,28h,28h,28h,28h,28h,28h,00h,00h,00h
    db 00h,00h,00h,06h,06h,06h,59h,59h,06h,59h,00h,28h,00h,00h,00h,00h
    db 00h,00h,06h,59h,06h,59h,59h,59h,06h,59h,59h,59h,00h,00h,00h,00h
    db 00h,00h,06h,59h,06h,06h,59h,59h,59h,06h,59h,59h,59h,00h,00h,00h
    db 00h,00h,06h,06h,59h,59h,59h,59h,06h,06h,06h,06h,00h,00h,00h,00h
    db 00h,00h,00h,00h,59h,59h,59h,59h,59h,59h,59h,00h,00h,00h,00h,00h
    db 00h,28h,28h,28h,28h,20h,28h,28h,20h,28h,28h,00h,00h,00h,00h,00h
    db 59h,59h,28h,28h,28h,20h,20h,20h,20h,28h,00h,00h,00h,00h,00h,00h
    db 59h,59h,00h,20h,20h,2Ch,20h,20h,2Ch,20h,20h,00h,00h,00h,00h,00h
    db 00h,00h,20h,20h,20h,20h,20h,20h,20h,20h,20h,06h,00h,00h,00h,00h
    db 00h,20h,20h,20h,20h,20h,20h,20h,20h,20h,06h,06h,00h,00h,00h,00h
    db 06h,20h,20h,00h,00h,00h,00h,00h,00h,00h,06h,06h,00h,00h,00h,00h
    db 06h,06h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 06h,06h,06h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h

; ------------------------------------------------------------------------------
; 4. SUPER MARIO - STANDING (16x32 = 512 bytes)
; ------------------------------------------------------------------------------
spr_mario_super_stand:
    db 00h,00h,00h,00h,00h,28h,28h,28h,28h,28h,28h,00h,00h,00h,00h,00h ; Row 0
    db 00h,00h,00h,00h,28h,28h,28h,28h,28h,28h,28h,28h,00h,00h,00h,00h ; Row 1
    db 00h,00h,00h,28h,28h,28h,28h,28h,28h,28h,28h,28h,28h,28h,00h,00h ; Row 2
    db 00h,00h,00h,06h,06h,06h,59h,59h,59h,06h,59h,00h,00h,00h,00h,00h ; Row 3
    db 00h,00h,06h,59h,06h,59h,59h,59h,59h,06h,59h,59h,00h,00h,00h,00h ; Row 4
    db 00h,00h,06h,59h,06h,06h,59h,59h,59h,06h,59h,59h,59h,00h,00h,00h ; Row 5
    db 00h,00h,06h,59h,59h,59h,59h,59h,59h,59h,59h,59h,59h,59h,00h,00h ; Row 6
    db 00h,00h,06h,06h,59h,59h,59h,59h,06h,06h,06h,06h,06h,00h,00h,00h ; Row 7
    db 00h,00h,00h,06h,59h,59h,59h,06h,06h,06h,06h,06h,00h,00h,00h,00h ; Row 8
    db 00h,00h,00h,00h,59h,59h,59h,59h,59h,59h,59h,00h,00h,00h,00h,00h ; Row 9
    db 00h,00h,00h,00h,00h,59h,59h,59h,59h,59h,00h,00h,00h,00h,00h,00h ; Row 10: Neck
    db 00h,00h,00h,28h,28h,28h,20h,28h,28h,20h,28h,28h,00h,00h,00h,00h ; Row 11: Shoulders
    db 00h,00h,28h,28h,28h,28h,20h,28h,28h,20h,28h,28h,28h,00h,00h,00h ; Row 12
    db 00h,28h,28h,28h,28h,28h,20h,28h,28h,20h,28h,28h,28h,28h,00h,00h ; Row 13
    db 00h,28h,28h,28h,28h,28h,20h,20h,20h,20h,28h,28h,28h,28h,00h,00h ; Row 14
    db 00h,28h,28h,28h,28h,20h,20h,20h,20h,20h,20h,28h,28h,28h,00h,00h ; Row 15
    db 00h,59h,59h,28h,28h,20h,2Ch,20h,20h,2Ch,20h,28h,28h,59h,59h,00h ; Row 16: Buttons
    db 00h,59h,59h,59h,28h,20h,20h,20h,20h,20h,20h,28h,59h,59h,59h,00h ; Row 17: Hands
    db 00h,59h,59h,59h,00h,20h,20h,20h,20h,20h,20h,00h,59h,59h,59h,00h ; Row 18
    db 00h,59h,59h,00h,20h,20h,20h,20h,20h,20h,20h,20h,00h,59h,59h,00h ; Row 19: Overalls
    db 00h,00h,00h,00h,20h,20h,20h,20h,20h,20h,20h,20h,00h,00h,00h,00h ; Row 20
    db 00h,00h,00h,00h,20h,20h,20h,20h,20h,20h,20h,20h,00h,00h,00h,00h ; Row 21
    db 00h,00h,00h,20h,20h,20h,20h,00h,00h,20h,20h,20h,20h,00h,00h,00h ; Row 22: Thighs
    db 00h,00h,00h,20h,20h,20h,20h,00h,00h,20h,20h,20h,20h,00h,00h,00h ; Row 23
    db 00h,00h,00h,20h,20h,20h,00h,00h,00h,00h,20h,20h,20h,00h,00h,00h ; Row 24
    db 00h,00h,00h,20h,20h,20h,00h,00h,00h,00h,20h,20h,20h,00h,00h,00h ; Row 25: Knees
    db 00h,00h,00h,20h,20h,20h,00h,00h,00h,00h,20h,20h,20h,00h,00h,00h ; Row 26
    db 00h,00h,00h,20h,20h,20h,00h,00h,00h,00h,20h,20h,20h,00h,00h,00h ; Row 27: Shins
    db 00h,00h,06h,06h,06h,06h,00h,00h,00h,00h,06h,06h,06h,06h,00h,00h ; Row 28: Boots top
    db 00h,00h,06h,06h,06h,06h,00h,00h,00h,00h,06h,06h,06h,06h,00h,00h ; Row 29
    db 00h,06h,06h,06h,06h,06h,00h,00h,00h,00h,06h,06h,06h,06h,06h,00h ; Row 30
    db 00h,06h,06h,06h,06h,06h,00h,00h,00h,00h,06h,06h,06h,06h,06h,00h ; Row 31: Boots sole

; ------------------------------------------------------------------------------
; 5. SUPER MARIO - RUNNING (16x32 = 512 bytes)
; ------------------------------------------------------------------------------
spr_mario_super_run:
    db 00h,00h,00h,00h,00h,28h,28h,28h,28h,28h,28h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,28h,28h,28h,28h,28h,28h,28h,28h,00h,00h,00h,00h
    db 00h,00h,00h,28h,28h,28h,28h,28h,28h,28h,28h,28h,28h,28h,00h,00h
    db 00h,00h,00h,06h,06h,06h,59h,59h,59h,06h,59h,00h,00h,00h,00h,00h
    db 00h,00h,06h,59h,06h,59h,59h,59h,59h,06h,59h,59h,00h,00h,00h,00h
    db 00h,00h,06h,59h,06h,06h,59h,59h,59h,06h,59h,59h,59h,00h,00h,00h
    db 00h,00h,06h,59h,59h,59h,59h,59h,59h,59h,59h,59h,59h,59h,00h,00h
    db 00h,00h,06h,06h,59h,59h,59h,59h,06h,06h,06h,06h,06h,00h,00h,00h
    db 00h,00h,00h,06h,59h,59h,59h,06h,06h,06h,06h,06h,00h,00h,00h,00h
    db 00h,00h,00h,00h,59h,59h,59h,59h,59h,59h,59h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,59h,59h,59h,59h,59h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,28h,28h,28h,20h,28h,28h,20h,28h,00h,00h,00h,00h,00h
    db 00h,00h,28h,28h,28h,28h,20h,28h,28h,20h,28h,28h,00h,00h,00h,00h
    db 00h,28h,28h,28h,28h,28h,20h,20h,28h,20h,28h,28h,59h,59h,00h,00h
    db 00h,28h,28h,28h,28h,20h,20h,20h,20h,20h,28h,59h,59h,59h,00h,00h
    db 59h,59h,28h,28h,20h,20h,2Ch,20h,20h,20h,20h,59h,59h,00h,00h,00h
    db 59h,59h,59h,28h,20h,20h,20h,20h,20h,20h,20h,00h,00h,00h,00h,00h
    db 59h,59h,00h,00h,20h,20h,20h,20h,20h,20h,20h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,20h,20h,20h,20h,20h,20h,20h,00h,00h,00h,00h,00h
    db 00h,00h,00h,20h,20h,20h,20h,20h,20h,20h,20h,20h,00h,00h,00h,00h
    db 00h,00h,20h,20h,20h,20h,00h,00h,20h,20h,20h,20h,20h,00h,00h,00h
    db 00h,20h,20h,20h,20h,00h,00h,00h,00h,20h,20h,20h,20h,06h,00h,00h
    db 00h,20h,20h,20h,00h,00h,00h,00h,00h,00h,20h,20h,06h,06h,00h,00h
    db 06h,20h,20h,00h,00h,00h,00h,00h,00h,00h,00h,20h,06h,06h,00h,00h
    db 06h,06h,20h,00h,00h,00h,00h,00h,00h,00h,00h,00h,06h,06h,00h,00h
    db 06h,06h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,06h,06h,00h,00h
    db 06h,06h,06h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 06h,06h,06h,06h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h

; ------------------------------------------------------------------------------
; 6. SUPER MARIO - JUMPING (16x32 = 512 bytes)
; ------------------------------------------------------------------------------
spr_mario_super_jump:
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,59h,59h,59h,00h ; Raised hand
    db 00h,00h,00h,00h,00h,28h,28h,28h,28h,28h,28h,00h,59h,59h,59h,00h
    db 00h,00h,00h,00h,28h,28h,28h,28h,28h,28h,28h,28h,28h,28h,28h,00h
    db 00h,00h,00h,28h,28h,28h,28h,28h,28h,28h,28h,28h,28h,28h,00h,00h
    db 00h,00h,00h,06h,06h,06h,59h,59h,59h,06h,59h,00h,28h,28h,00h,00h
    db 00h,00h,06h,59h,06h,59h,59h,59h,59h,06h,59h,59h,28h,28h,00h,00h
    db 00h,00h,06h,59h,06h,06h,59h,59h,59h,06h,59h,59h,59h,00h,00h,00h
    db 00h,00h,06h,59h,59h,59h,59h,59h,59h,59h,59h,59h,59h,59h,00h,00h
    db 00h,00h,06h,06h,59h,59h,59h,59h,06h,06h,06h,06h,06h,00h,00h,00h
    db 00h,00h,00h,06h,59h,59h,59h,06h,06h,06h,06h,06h,00h,00h,00h,00h
    db 00h,00h,00h,00h,59h,59h,59h,59h,59h,59h,59h,00h,00h,00h,00h,00h
    db 00h,00h,28h,28h,28h,28h,20h,28h,28h,20h,28h,28h,00h,00h,00h,00h
    db 00h,28h,28h,28h,28h,28h,20h,28h,28h,20h,28h,28h,00h,00h,00h,00h
    db 59h,59h,28h,28h,28h,20h,20h,20h,20h,20h,28h,00h,00h,00h,00h,00h
    db 59h,59h,59h,28h,20h,20h,2Ch,20h,20h,2Ch,20h,00h,00h,00h,00h,00h
    db 59h,59h,00h,00h,20h,20h,20h,20h,20h,20h,20h,00h,00h,00h,00h,00h
    db 00h,00h,00h,20h,20h,20h,20h,20h,20h,20h,20h,20h,00h,00h,00h,00h
    db 00h,00h,20h,20h,20h,20h,20h,20h,20h,20h,20h,20h,20h,00h,00h,00h
    db 00h,20h,20h,20h,20h,00h,00h,00h,00h,20h,20h,20h,20h,06h,00h,00h
    db 00h,20h,20h,20h,00h,00h,00h,00h,00h,00h,20h,20h,06h,06h,00h,00h
    db 06h,20h,20h,00h,00h,00h,00h,00h,00h,00h,00h,20h,06h,06h,00h,00h
    db 06h,06h,20h,00h,00h,00h,00h,00h,00h,00h,00h,00h,06h,06h,00h,00h
    db 06h,06h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,06h,06h,00h,00h
    db 06h,06h,06h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 06h,06h,06h,06h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h

; ------------------------------------------------------------------------------
; 7. GOOMBA - WALKING (16x16 = 256 bytes)
; ------------------------------------------------------------------------------
spr_goomba_walk:
    db 00h,00h,00h,00h,00h,00h,06h,06h,06h,06h,00h,00h,00h,00h,00h,00h ; Row 0
    db 00h,00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h,00h ; Row 1
    db 00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h ; Row 2
    db 00h,00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h,00h ; Row 3
    db 00h,00h,06h,06h,01h,01h,06h,06h,06h,06h,01h,01h,06h,06h,00h,00h ; Row 4: Eyebrows
    db 00h,06h,06h,06h,0Fh,01h,06h,06h,06h,06h,01h,0Fh,06h,06h,06h,00h ; Row 5: Eyes
    db 00h,06h,06h,06h,0Fh,01h,06h,06h,06h,06h,01h,0Fh,06h,06h,06h,00h ; Row 6: Eyes
    db 06h,06h,06h,06h,0Fh,0Fh,06h,06h,06h,06h,0Fh,0Fh,06h,06h,06h,06h ; Row 7
    db 06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h ; Row 8
    db 00h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,00h ; Row 9
    db 00h,00h,00h,00h,59h,59h,59h,59h,59h,59h,59h,59h,00h,00h,00h,00h ; Row 10: Stem
    db 00h,00h,00h,00h,59h,59h,59h,59h,59h,59h,59h,59h,00h,00h,00h,00h ; Row 11: Stem
    db 00h,00h,01h,01h,01h,59h,59h,59h,59h,59h,59h,01h,01h,01h,00h,00h ; Row 12: Feet
    db 00h,01h,01h,01h,01h,01h,00h,00h,00h,00h,01h,01h,01h,01h,01h,00h ; Row 13: Feet
    db 00h,01h,01h,01h,01h,01h,00h,00h,00h,00h,01h,01h,01h,01h,01h,00h ; Row 14: Feet
    db 00h,00h,01h,01h,01h,00h,00h,00h,00h,00h,00h,01h,01h,01h,00h,00h ; Row 15: Soles

; ------------------------------------------------------------------------------
; 8. GOOMBA - FLATTENED (16x16 = 256 bytes, bottom-aligned)
; ------------------------------------------------------------------------------
spr_goomba_flat:
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h ; Squashed cap
    db 06h,06h,06h,0Fh,01h,06h,06h,06h,06h,06h,06h,01h,0Fh,06h,06h,06h ; Squashed eyes
    db 06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h
    db 00h,00h,01h,01h,59h,59h,59h,59h,59h,59h,59h,59h,01h,01h,00h,00h
    db 00h,01h,01h,01h,01h,59h,59h,59h,59h,59h,59h,01h,01h,01h,01h,00h
    db 00h,01h,01h,01h,00h,00h,00h,00h,00h,00h,00h,00h,01h,01h,01h,00h

; ------------------------------------------------------------------------------
; 9. KOOPA TROOPA - WALKING (16x16 = 256 bytes)
; ------------------------------------------------------------------------------
spr_koopa_walk:
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,2Ch,2Ch,2Ch,00h,00h,00h,00h ; Row 0: Head top
    db 00h,00h,00h,00h,00h,00h,00h,00h,2Ch,2Ch,0Fh,01h,2Ch,00h,00h,00h ; Row 1: Eye
    db 00h,00h,00h,00h,00h,00h,00h,00h,2Ch,2Ch,0Fh,01h,2Ch,2Ch,00h,00h ; Row 2: Beak
    db 00h,00h,00h,00h,00h,00h,00h,00h,2Ch,2Ch,2Ch,2Ch,2Ch,00h,00h,00h ; Row 3: Chin
    db 00h,00h,00h,00h,02h,02h,02h,02h,2Ch,2Ch,00h,00h,00h,00h,00h,00h ; Row 4: Neck + shell
    db 00h,00h,00h,02h,2Fh,2Fh,2Fh,2Fh,02h,2Ch,00h,00h,00h,00h,00h,00h ; Row 5: Shell top
    db 00h,00h,02h,2Fh,2Fh,0Fh,2Fh,2Fh,2Fh,02h,00h,00h,00h,00h,00h,00h ; Row 6: Shell pattern
    db 00h,02h,2Fh,2Fh,2Fh,2Fh,2Fh,0Fh,2Fh,2Fh,02h,00h,00h,00h,00h,00h ; Row 7
    db 00h,02h,2Fh,0Fh,2Fh,2Fh,2Fh,2Fh,2Fh,2Fh,02h,2Ch,2Ch,00h,00h,00h ; Row 8: Shell + arm
    db 00h,02h,2Fh,2Fh,2Fh,2Fh,2Fh,2Fh,2Fh,02h,2Ch,2Ch,00h,00h,00h,00h ; Row 9
    db 00h,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,00h,00h,00h,00h,00h,00h ; Row 10: White rim
    db 00h,00h,0Fh,0Fh,2Ch,2Ch,2Ch,2Ch,0Fh,0Fh,00h,00h,00h,00h,00h,00h ; Row 11: Belly
    db 00h,00h,00h,2Ch,2Ch,00h,00h,2Ch,2Ch,00h,00h,00h,00h,00h,00h,00h ; Row 12: Legs
    db 00h,00h,00h,2Ch,2Ch,00h,00h,2Ch,2Ch,00h,00h,00h,00h,00h,00h,00h ; Row 13: Legs
    db 00h,00h,2Ch,2Ch,2Ch,2Ch,00h,2Ch,2Ch,2Ch,2Ch,00h,00h,00h,00h,00h ; Row 14: Feet
    db 00h,00h,2Ch,2Ch,2Ch,2Ch,00h,2Ch,2Ch,2Ch,2Ch,00h,00h,00h,00h,00h ; Row 15: Feet

; ------------------------------------------------------------------------------
; 10. KOOPA SHELL (16x16 = 256 bytes, bottom-aligned)
; ------------------------------------------------------------------------------
spr_koopa_shell:
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,02h,02h,02h,02h,02h,02h,00h,00h,00h,00h,00h ; Shell dome
    db 00h,00h,00h,02h,02h,2Fh,2Fh,2Fh,2Fh,2Fh,2Fh,02h,02h,00h,00h,00h
    db 00h,00h,02h,2Fh,2Fh,0Fh,2Fh,2Fh,2Fh,2Fh,0Fh,2Fh,2Fh,02h,00h,00h
    db 00h,02h,2Fh,2Fh,2Fh,2Fh,2Fh,0Fh,0Fh,2Fh,2Fh,2Fh,2Fh,2Fh,02h,00h
    db 00h,02h,2Fh,0Fh,2Fh,2Fh,2Fh,2Fh,2Fh,2Fh,2Fh,2Fh,0Fh,2Fh,02h,00h
    db 00h,02h,2Fh,2Fh,2Fh,2Fh,2Fh,2Fh,2Fh,2Fh,2Fh,2Fh,2Fh,2Fh,02h,00h
    db 00h,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,00h ; White rim
    db 00h,00h,0Fh,0Fh,01h,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,01h,0Fh,0Fh,00h,00h ; Underside
    db 00h,00h,00h,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,00h,00h,00h
    db 00h,00h,00h,00h,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,00h,00h,00h,00h

; ------------------------------------------------------------------------------
; 11. SUPER MUSHROOM POWER-UP (16x16 = 256 bytes)
; ------------------------------------------------------------------------------
spr_mushroom:
    db 00h,00h,00h,00h,00h,28h,28h,28h,28h,28h,28h,00h,00h,00h,00h,00h ; Row 0
    db 00h,00h,00h,28h,28h,28h,0Fh,0Fh,0Fh,0Fh,28h,28h,28h,00h,00h,00h ; Row 1: Top spot
    db 00h,00h,28h,28h,28h,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,28h,28h,28h,00h,00h ; Row 2
    db 00h,28h,28h,28h,28h,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,28h,28h,28h,28h,00h ; Row 3
    db 00h,28h,0Fh,0Fh,28h,28h,0Fh,0Fh,0Fh,0Fh,28h,28h,0Fh,0Fh,28h,00h ; Row 4: Side spots
    db 28h,0Fh,0Fh,0Fh,0Fh,28h,28h,28h,28h,28h,28h,0Fh,0Fh,0Fh,0Fh,28h ; Row 5
    db 28h,0Fh,0Fh,0Fh,0Fh,28h,28h,28h,28h,28h,28h,0Fh,0Fh,0Fh,0Fh,28h ; Row 6
    db 28h,28h,0Fh,0Fh,28h,28h,28h,28h,28h,28h,28h,28h,0Fh,0Fh,28h,28h ; Row 7
    db 28h,28h,28h,28h,28h,28h,28h,28h,28h,28h,28h,28h,28h,28h,28h,28h ; Row 8
    db 00h,28h,28h,28h,59h,59h,59h,59h,59h,59h,59h,59h,28h,28h,28h,00h ; Row 9: Cap rim
    db 00h,00h,00h,59h,59h,59h,01h,59h,59h,01h,59h,59h,59h,00h,00h,00h ; Row 10: Stem eyes
    db 00h,00h,00h,59h,59h,59h,01h,59h,59h,01h,59h,59h,59h,00h,00h,00h ; Row 11
    db 00h,00h,00h,59h,59h,59h,59h,59h,59h,59h,59h,59h,59h,00h,00h,00h ; Row 12
    db 00h,00h,00h,59h,59h,59h,59h,59h,59h,59h,59h,59h,59h,00h,00h,00h ; Row 13
    db 00h,00h,00h,00h,59h,59h,59h,59h,59h,59h,59h,59h,00h,00h,00h,00h ; Row 14
    db 00h,00h,00h,00h,00h,59h,59h,59h,59h,59h,59h,00h,00h,00h,00h,00h ; Row 15

; ------------------------------------------------------------------------------
; 12. GOLD COIN SPRITE (16x16 = 256 bytes)
; ------------------------------------------------------------------------------
spr_coin:
    db 00h,00h,00h,00h,00h,00h,01h,01h,01h,01h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,01h,2Ch,2Ch,2Ch,2Ch,01h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,01h,2Ch,0Fh,2Ch,2Ch,2Ch,2Ch,01h,00h,00h,00h,00h
    db 00h,00h,00h,00h,01h,2Ch,0Fh,2Ch,01h,2Ch,2Ch,01h,00h,00h,00h,00h
    db 00h,00h,00h,01h,2Ch,0Fh,2Ch,2Ch,01h,2Ch,2Ch,2Ch,01h,00h,00h,00h
    db 00h,00h,00h,01h,2Ch,0Fh,2Ch,2Ch,01h,2Ch,2Ch,2Ch,01h,00h,00h,00h
    db 00h,00h,00h,01h,2Ch,0Fh,2Ch,2Ch,01h,2Ch,2Ch,2Ch,01h,00h,00h,00h
    db 00h,00h,00h,01h,2Ch,0Fh,2Ch,2Ch,01h,2Ch,2Ch,2Ch,01h,00h,00h,00h
    db 00h,00h,00h,01h,2Ch,0Fh,2Ch,2Ch,01h,2Ch,2Ch,2Ch,01h,00h,00h,00h
    db 00h,00h,00h,01h,2Ch,0Fh,2Ch,2Ch,01h,2Ch,2Ch,2Ch,01h,00h,00h,00h
    db 00h,00h,00h,01h,2Ch,0Fh,2Ch,2Ch,01h,2Ch,2Ch,2Ch,01h,00h,00h,00h
    db 00h,00h,00h,01h,2Ch,0Fh,2Ch,2Ch,01h,2Ch,2Ch,2Ch,01h,00h,00h,00h
    db 00h,00h,00h,00h,01h,2Ch,2Ch,2Ch,01h,2Ch,2Ch,01h,00h,00h,00h,00h
    db 00h,00h,00h,00h,01h,2Ch,2Ch,2Ch,2Ch,2Ch,2Ch,01h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,01h,2Ch,2Ch,2Ch,2Ch,01h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,01h,01h,01h,01h,00h,00h,00h,00h,00h,00h

; ------------------------------------------------------------------------------
; 13. FLAGPOLE TOP & PENNANT FLAG (16x16 = 256 bytes)
; ------------------------------------------------------------------------------
spr_flagpole_flag:
    db 00h,00h,00h,00h,00h,00h,00h,0Ah,0Ah,00h,00h,00h,00h,00h,00h,00h ; Finial ball
    db 00h,00h,00h,00h,00h,00h,0Ah,0Ah,0Ah,0Ah,00h,00h,00h,00h,00h,00h ; Finial ball
    db 00h,00h,00h,00h,00h,00h,00h,0Ah,0Ah,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,0Fh,0Fh,0Ah,0Ah,00h,00h,00h,00h,00h,00h,00h ; Flag top
    db 00h,00h,00h,0Fh,0Fh,0Fh,0Fh,0Ah,0Ah,00h,00h,00h,00h,00h,00h,00h
    db 00h,0Fh,0Fh,0Fh,02h,0Fh,0Fh,0Ah,0Ah,00h,00h,00h,00h,00h,00h,00h ; Flag emblem
    db 0Fh,0Fh,0Fh,02h,02h,0Fh,0Fh,0Ah,0Ah,00h,00h,00h,00h,00h,00h,00h
    db 00h,0Fh,0Fh,0Fh,02h,0Fh,0Fh,0Ah,0Ah,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,0Fh,0Fh,0Fh,0Fh,0Ah,0Ah,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,0Fh,0Fh,0Ah,0Ah,00h,00h,00h,00h,00h,00h,00h ; Flag bottom
    db 00h,00h,00h,00h,00h,00h,00h,0Ah,0Ah,00h,00h,00h,00h,00h,00h,00h ; Pole shaft
    db 00h,00h,00h,00h,00h,00h,00h,0Ah,0Ah,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,0Ah,0Ah,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,0Ah,0Ah,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,0Ah,0Ah,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,0Ah,0Ah,00h,00h,00h,00h,00h,00h,00h

; ==============================================================================
; MODULE 7 (PART B): KEY STATE BINDING & CONTROL INPUTS
; Author: Talia (Phase 3 - Step 2)
; ==============================================================================

; Functional Input Flags (Updated every frame by ProcessGameControls)
ctrl_move_dir       db  0           ; -1 (0FFh) = Left, 0 = Neutral, 1 = Right
ctrl_run_held       db  0           ; 1 = Left Shift held (Run), 0 = Walk
ctrl_jump_held      db  0           ; 1 = Spacebar currently held down
ctrl_jump_pressed   db  0           ; 1 = Spacebar newly pressed this frame (edge trigger)
ctrl_pause_pressed  db  0           ; 1 = 'P' newly pressed this frame (edge trigger)
ctrl_esc_pressed    db  0           ; 1 = 'ESC' newly pressed this frame (edge trigger)
ctrl_enter_pressed  db  0           ; 1 = 'ENTER' newly pressed this frame (edge trigger)
ctrl_up_pressed     db  0           ; 1 = 'UP' newly pressed this frame (edge trigger)
ctrl_down_pressed   db  0           ; 1 = 'DOWN' newly pressed this frame (edge trigger)

; Previous-frame edge-detection latches (prevents rapid toggling while held)
prev_key_space      db  0
prev_key_p          db  0
prev_key_esc        db  0
prev_key_enter      db  0
prev_key_up         db  0
prev_key_down       db  0

; Procedure: ProcessGameControls
; Purpose:   Reads Amna's 128-byte key_states lookup table and binds raw hardware
;            key states into clean functional game flags (movement direction,
;            run modifier, jump hold/edge trigger, pause edge trigger, and ESC).
; Inputs:    Reads [key_states + scan_code] and previous frame key latches
; Outputs:   Updates ctrl_move_dir, ctrl_run_held, ctrl_jump_held,
;            ctrl_jump_pressed, ctrl_pause_pressed, and ctrl_esc_pressed
; Registers: Preserves ALL
ProcessGameControls:
    push ax
    push bx

    ; 1. Horizontal Direction Binding (Left Arrow = -1, Right Arrow = +1)
    xor al, al                      ; AL = 0 (default neutral direction)

    cmp byte [key_states + KEY_LEFT], 1
    jne .check_right
    dec al                          ; AL = -1 (0FFh) for Left

.check_right:
    cmp byte [key_states + KEY_RIGHT], 1
    jne .store_dir
    inc al                          ; AL += 1 (+1 if Right only, 0 if Left+Right)

.store_dir:
    mov [ctrl_move_dir], al

    ; 2. Run Modifier Binding (Left Shift)
    mov al, [key_states + KEY_LSHIFT]
    mov [ctrl_run_held], al

    ; 3. Jump Binding (Spacebar - continuous hold + single-press edge trigger)
    mov al, [key_states + KEY_SPACE]
    mov [ctrl_jump_held], al

    mov bl, [prev_key_space]
    mov [prev_key_space], al        ; Update latch for next frame

    xor ah, ah
    cmp al, 1
    jne .store_jump_edge
    cmp bl, 0
    jne .store_jump_edge
    mov ah, 1

.store_jump_edge:
    mov [ctrl_jump_pressed], ah

    ; 4. Pause Toggle Binding ('P' Key - rising edge trigger only)
    mov al, [key_states + KEY_P]
    mov bl, [prev_key_p]
    mov [prev_key_p], al

    xor ah, ah
    cmp al, 1
    jne .store_pause_edge
    cmp bl, 0
    jne .store_pause_edge
    mov ah, 1

.store_pause_edge:
    mov [ctrl_pause_pressed], ah

    ; 5. Escape / Back-to-Title Binding ('ESC' Key - rising edge trigger only)
    mov al, [key_states + KEY_ESC]
    mov bl, [prev_key_esc]
    mov [prev_key_esc], al

    xor ah, ah
    cmp al, 1
    jne .store_esc_edge
    cmp bl, 0
    jne .store_esc_edge
    mov ah, 1

.store_esc_edge:
    mov [ctrl_esc_pressed], ah

    ; 6. Enter Key Binding ('ENTER' Key - rising edge trigger only)
    mov al, [key_states + KEY_ENTER]
    mov bl, [prev_key_enter]
    mov [prev_key_enter], al

    xor ah, ah
    cmp al, 1
    jne .store_enter_edge
    cmp bl, 0
    jne .store_enter_edge
    mov ah, 1

.store_enter_edge:
    mov [ctrl_enter_pressed], ah

    ; 7. Menu Up/Down Bindings (rising edge trigger)
    mov al, [key_states + KEY_UP]
    mov bl, [prev_key_up]
    mov [prev_key_up], al

    xor ah, ah
    cmp al, 1
    jne .store_up_edge
    cmp bl, 0
    jne .store_up_edge
    mov ah, 1

.store_up_edge:
    mov [ctrl_up_pressed], ah

    mov al, [key_states + KEY_DOWN]
    mov bl, [prev_key_down]
    mov [prev_key_down], al

    xor ah, ah
    cmp al, 1
    jne .store_down_edge
    cmp bl, 0
    jne .store_down_edge
    mov ah, 1

.store_down_edge:
    mov [ctrl_down_pressed], ah

    pop bx
    pop ax
    ret

; ==============================================================================
; MODULE 8: SYSTEM TIMER INTERRUPT (INT 08h) & GAME CLOCK
; Author: Rayyan (Phase 3 - Step 3)
; ==============================================================================

; Timer Constants (18.2065 Hz standard BIOS PIT tick rate = ~18.2 FPS)
TIMER_INT_VEC       equ 08h         ; Hardware IRQ0 system timer interrupt
TICKS_PER_SECOND    equ 18          ; Base ticks per second (18.2 Hz)
LEAP_SEC_INTERVAL   equ 5           ; Add 1 extra tick every 5s (5 * 18.2 = 91 ticks)

; Procedure: HookTimerISR
; Purpose:   Saves the original BIOS INT 08h interrupt vector and installs our
;            custom TimerISR handler via DOS INT 21h services (AH=35h / AH=25h).
; Inputs:    None
; Outputs:   Saves [old_timer_off], [old_timer_seg], sets [timer_hooked] = 1
; Registers: Preserves ALL
HookTimerISR:
    push ax
    push bx
    push dx
    push ds
    push es

    ; Avoid double-hooking if already active
    cmp byte [cs:timer_hooked], 1
    je hooktimer_exit

    ; Get existing INT 08h vector -> ES:BX
    mov ah, 35h
    mov al, TIMER_INT_VEC
    int 21h
    mov [cs:old_timer_off], bx
    mov [cs:old_timer_seg], es

    ; Install custom TimerISR -> DS:DX
    cli                             ; Disable interrupts while updating IVT
    mov ax, cs
    mov ds, ax
    mov dx, TimerISR
    mov ah, 25h
    mov al, TIMER_INT_VEC
    int 21h
    mov byte [cs:timer_hooked], 1
    sti                             ; Re-enable interrupts

hooktimer_exit:
    pop es
    pop ds
    pop dx
    pop bx
    pop ax
    ret

; Procedure: UnhookTimerISR
; Purpose:   Restores the original BIOS INT 08h interrupt vector on program exit
;            so DOSBox clock and system timers remain completely intact.
; Inputs:    None
; Outputs:   Restores IVT entry 08h if [timer_hooked] == 1
; Registers: Preserves ALL
UnhookTimerISR:
    push ax
    push dx
    push ds

    cmp byte [cs:timer_hooked], 1
    jne unhooktimer_exit

    cli                             ; Disable interrupts while restoring IVT
    mov dx, [cs:old_timer_off]
    mov ds, [cs:old_timer_seg]
    mov ah, 25h
    mov al, TIMER_INT_VEC
    int 21h
    mov byte [cs:timer_hooked], 0
    sti                             ; Re-enable interrupts

unhooktimer_exit:
    pop ds
    pop dx
    pop ax
    ret

; Interrupt Service Routine: TimerISR
; Purpose:   Hardware IRQ0 handler (18.2 Hz). Increments [timer_ticks] and
;            chains directly to the original BIOS INT 08h handler (which sends EOI
;            and maintains the BIOS time-of-day clock).
; Inputs:    Hardware IRQ0
; Outputs:   Increments [cs:timer_ticks]
; Registers: Preserves ALL (chains via far JMP to original ISR)
TimerISR:
    inc word [cs:timer_ticks]       ; Advance monotonic frame/tick counter
    jmp far [cs:old_timer_off]      ; Chain to original BIOS INT 08h (sends EOI + IRET)

; Procedure: WaitNextFrame
; Purpose:   Synchronizes the main game loop to a steady 18.2 FPS by waiting
;            until [timer_ticks] advances past [last_frame_tick].
;            Prevents CPU-speed dependency without fixed delay loops.
; Inputs:    Reads [timer_ticks], reads/updates [last_frame_tick]
; Outputs:   Updates [last_frame_tick] to current tick
; Registers: Preserves ALL
WaitNextFrame:
    push ax

    mov ax, [cs:last_frame_tick]

waitframe_spin:
    hlt                             ; Yield CPU cleanly until next hardware interrupt
    cmp ax, [cs:timer_ticks]
    je waitframe_spin               ; Wait until TimerISR increments timer_ticks

    mov ax, [cs:timer_ticks]
    mov [cs:last_frame_tick], ax    ; Record tick for current frame

    pop ax
    ret

; Procedure: UpdateGameClock
; Purpose:   Counts real elapsed seconds from hardware timer ticks and decrements
;            [level_time] once per second (from 300 down to 0).
;            Freezes countdown when game is paused (game_state == 2) or inactive.
; Inputs:    Reads [game_state], updates [sec_tick_accum], [sec_leap_count], [level_time]
; Outputs:   Decrements [level_time] by 1 every real second
; Registers: Preserves ALL
UpdateGameClock:
    push ax

    ; Freeze clock if game is paused (state 2)
    cmp byte [game_state], 2
    je updateclock_exit

    ; Do not decrement below 0
    cmp word [level_time], 0
    je updateclock_exit

    ; Increment per-second tick accumulator
    inc byte [sec_tick_accum]

    ; Determine target ticks for this second (18 ticks normally, 19 every 5th second)
    mov al, TICKS_PER_SECOND
    cmp byte [sec_leap_count], LEAP_SEC_INTERVAL - 1
    jb updateclock_check_target
    inc al                          ; 19 ticks on 5th second -> exact 18.2 Hz average

updateclock_check_target:
    cmp [sec_tick_accum], al
    jb updateclock_exit

    ; One full real second has elapsed
    mov byte [sec_tick_accum], 0
    inc byte [sec_leap_count]
    cmp byte [sec_leap_count], LEAP_SEC_INTERVAL
    jb updateclock_dec_time
    mov byte [sec_leap_count], 0

updateclock_dec_time:
    dec word [level_time]           ; Count down 1 second on HUD clock

updateclock_exit:
    pop ax
    ret
; ==============================================================================
; MODULE 9 & MODULE 10: 12.4 FIXED-POINT PHYSICS & TILE COLLISION
; Author: Rayyan (Phase 4 - Step 1)
; ==============================================================================

; Collision & Physics Constants
MARIO_HITBOX_W      equ 16          ; Mario collision width (16 px)
MARIO_H_SMALL       equ 16          ; Small Mario height (16 px)
MARIO_H_SUPER       equ 32          ; Super Mario height (32 px)
PIT_DEATH_Y         equ 192         ; World Y threshold for bottomless pit death
MARIO_SPAWN_X       equ 0200h       ; 32.0 px in 12.4 fixed-point (32 << 4)
MARIO_SPAWN_Y       equ 0900h       ; 144.0 px in 12.4 fixed-point (144 << 4, row 9)
MARIO_SPAWN_Y_SUPER equ 0800h       ; 128.0 px in 12.4 fixed-point (128 << 4, tall)

; Procedure: InitMarioPhysics
; Purpose:   Resets Mario's 12.4 fixed-point position, velocity, ground state,
;            camera offset, and pit-death flag for level start or respawn.
; Inputs:    Reads [mario_form]
; Outputs:   Initializes [mario_world_x], [mario_world_y], [mario_vx], [mario_vy],
;            [mario_on_ground], [mario_facing_dir], [mario_dead_flag], [camera_x]
; Registers: Preserves ALL
InitMarioPhysics:
    push ax

    mov word [mario_world_x], MARIO_SPAWN_X
    mov word [mario_world_y], MARIO_SPAWN_Y
    cmp byte [mario_form], 1
    jne .set_zero_vel
    mov word [mario_world_y], MARIO_SPAWN_Y_SUPER

.set_zero_vel:
    mov word [mario_vx], 0000h
    mov word [mario_vy], 0000h
    mov byte [mario_on_ground], 1
    mov byte [mario_facing_dir], 0  ; 0 = Right, 1 = Left
    mov byte [mario_jump_held], 0
    mov byte [mario_dead_flag], 0
    mov word [camera_x], 0000h

    pop ax
    ret

; Procedure: IsTileSolid
; Purpose:   Checks whether a given tile code blocks Mario's movement.
;            Solid tiles are 01h (Ground) through 0Ah (Stair).
;            Non-solid tiles are 00h (Sky), 0Bh (Coin), and 0Ch (Flagpole).
; Inputs:    AL = tile_code (00h..0Ch)
; Outputs:   CF = 1 if solid, CF = 0 if non-solid
; Registers: Modifies FLAGS only; preserves ALL general registers
IsTileSolid:
    cmp al, TILE_GROUND             ; 01h
    jb .not_solid
    cmp al, TILE_STAIR              ; 0Ah
    ja .not_solid
    stc                             ; Solid (01h..0Ah)
    ret
.not_solid:
    clc                             ; Passable (00h, 0Bh, 0Ch)
    ret

; Procedure: CheckPointSolid
; Purpose:   Queries GetTile at world pixel (BX, DX), collects free coins (0Bh)
;            automatically on touch, and reports if the tile is solid.
; Inputs:    BX = world_x (pixels), DX = world_y (pixels)
; Outputs:   CF = 1 if solid tile, CF = 0 if passable; AL = tile_code
; Registers: Modifies AX and FLAGS; preserves BX, CX, DX, SI, DI
CheckPointSolid:
    push bx
    push dx

    ; Above top of map (y < 0) is treated as passable sky
    cmp dx, 0
    jl .point_passable

    push bx                         ; Param 1: px
    push dx                         ; Param 2: py
    call GetTile                    ; Returns AL = tile_code

    ; Auto-collect free-floating coins (TILE_COIN = 0Bh) on contact
    cmp al, TILE_COIN
    jne .test_solidity
    call CollectWorldCoin
    clc
    jmp .point_done

.test_solidity:
    call IsTileSolid                ; Sets CF = 1 if solid (01h..0Ah)
    jmp .point_done

.point_passable:
    mov al, TILE_SKY
    clc

.point_done:
    pop dx
    pop bx
    ret

; Procedure: CollectWorldCoin
; Purpose:   Replaces a touched TILE_COIN at world pixel (BX, DX) with TILE_SKY
;            and increments [coins] (with 100-coin 1-UP rollover) and score (+200).
; Inputs:    BX = world_x (pixels), DX = world_y (pixels)
; Outputs:   Updates [level_map_work], [coins], [lives], [score_low], [score_high]
; Registers: Preserves ALL
CollectWorldCoin:
    push ax
    push bx
    push cx
    push dx
    push si

    cmp bx, LEVEL_WIDTH_PX
    jae .coin_exit
    cmp dx, PIT_DEATH_Y
    jae .coin_exit

    ; Compute map offset = (row * 60) + col
    shr bx, 4                       ; BX = col
    shr dx, 4                       ; DX = row
    mov si, dx
    shl si, 6                       ; row * 64
    mov cx, dx
    shl cx, 2                       ; row * 4
    sub si, cx                      ; row * 60
    add si, bx                      ; row * 60 + col

    mov byte [level_map_work + si], TILE_SKY

    ; Increment coin count (wrap at 100 -> +1 life)
    inc byte [coins]
    cmp byte [coins], 100
    jb .add_coin_score
    mov byte [coins], 0
    cmp byte [lives], MAX_LIVES
    jae .add_coin_score
    inc byte [lives]

.add_coin_score:
    add word [score_low], 200
    adc word [score_high], 0

.coin_exit:
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; Procedure: UpdateMarioPhysics
; Purpose:   Executes full 12.4 fixed-point horizontal & vertical physics with
;            single-axis tile collision detection, variable jump height,
;            ceiling head-bump reaction, floor snapping, and pit death.
; Inputs:    Reads [key_states], updates [mario_world_x], [mario_world_y],
;            [mario_vx], [mario_vy], [mario_on_ground], [mario_dead_flag]
; Outputs:   Updated Mario physics & collision state for current frame
; Registers: Preserves ALL
UpdateMarioPhysics:
    push ax
    push bx
    push cx
    push dx
    push si
    push di

; Save previous frame's feet Y for enemy stomp detection
    mov ax, [mario_world_y]
    sar ax, 4
    add ax, MARIO_H_SMALL
    cmp byte [mario_form], 1
    jne .save_prev_feet
    add ax, 16
.save_prev_feet:
    mov [mario_prev_feet_y], ax
    ; ==========================================================================
    ; STEP 1: HORIZONTAL ACCELERATION, SPRINT CAP, & FRICTION (12.4 FIXED-POINT)
    ; ==========================================================================
    ; Determine active max horizontal speed (walk vs run with Left Shift)
    mov di, PHYS_MAX_WALK           ; Default max walk = 0018h (1.5 px/frame)
    cmp byte [key_states + KEY_LSHIFT], 1
    jne .check_horiz_keys
    mov di, PHYS_MAX_RUN            ; Sprint max run = 0028h (2.5 px/frame)

.check_horiz_keys:
    mov al, [key_states + KEY_LEFT]
    mov ah, [key_states + KEY_RIGHT]

    ; Both or neither pressed -> apply friction deceleration toward 0
    cmp al, ah
    je .apply_friction

    cmp ah, 1
    je .accel_right

    ; --- Accelerate Left ---
    mov byte [mario_facing_dir], 1  ; Facing left
    mov byte [mario_facing], 1
    mov ax, [mario_vx]
    sub ax, PHYS_ACCEL              ; vx -= 0.125 px/frame
    mov bx, di
    neg bx                          ; BX = -max_speed
    cmp ax, bx
    jge .store_vx
    mov ax, bx                      ; Clamp to -max_speed
    jmp .store_vx

.accel_right:
    ; --- Accelerate Right ---
    mov byte [mario_facing_dir], 0  ; Facing right
    mov byte [mario_facing], 0
    mov ax, [mario_vx]
    add ax, PHYS_ACCEL              ; vx += 0.125 px/frame
    cmp ax, di
    jle .store_vx
    mov ax, di                      ; Clamp to +max_speed
    jmp .store_vx

.apply_friction:
    mov ax, [mario_vx]
    cmp ax, 0
    je .store_vx
    jl .friction_negative

    ; Positive vx -> subtract friction without overshooting below 0
    sub ax, PHYS_FRICTION
    jge .store_vx
    xor ax, ax
    jmp .store_vx

.friction_negative:
    ; Negative vx -> add friction without overshooting above 0
    add ax, PHYS_FRICTION
    jle .store_vx
    xor ax, ax

.store_vx:
    mov [mario_vx], ax

    ; ==========================================================================
    ; STEP 2: HORIZONTAL MOVEMENT & SINGLE-AXIS X TILE COLLISION
    ; ==========================================================================
    mov ax, [mario_world_x]
    mov bx, [mario_vx]
    test bx, bx
    js .move_left_x

    ; Moving right or stationary (vx >= 0)
    add ax, bx                      ; Candidate new 12.4 world_x
    jc .clamp_x_right
    cmp ax, (LEVEL_WIDTH_PX - TILE_SIZE) << 4
    jbe .commit_x_candidate

.clamp_x_right:
    mov ax, (LEVEL_WIDTH_PX - TILE_SIZE) << 4
    mov word [mario_vx], 0
    jmp .commit_x_candidate

.move_left_x:
    ; Moving left (vx < 0): add signed bx; CF = 1 means no unsigned borrow below 0
    add ax, bx
    jc .commit_x_candidate
    xor ax, ax                      ; Underflowed below 0 -> clamp to X = 0
    mov word [mario_vx], 0

.commit_x_candidate:
    mov [mario_world_x], ax
    mov bx, ax
    sar bx, 4                       ; BX = left_x (pixels, 0..944)
    mov dx, [mario_world_y]
    sar dx, 4                       ; DX = top_y (signed pixels)

    mov si, dx
    add si, MARIO_H_SMALL - 2       ; Bottom sample Y for Small Mario
    cmp byte [mario_form], 1
    jne .x_sample_y_ready
    add si, 16                      ; Bottom sample Y for Super Mario (+16px)
.x_sample_y_ready:
    inc dx                          ; Top sample Y = top_y + 1

    ; Check direction of horizontal motion
    cmp word [mario_vx], 0
    jg .check_right_wall
    jl .check_left_wall
    jmp .step_jump_and_gravity

.check_right_wall:
    ; Sample right edge (BX + 15) at top_y+1 (DX), waist (Super), and bottom_y (SI)
    add bx, MARIO_HITBOX_W - 1      ; BX = right_x
    call CheckPointSolid
    jc .resolve_right_wall

    cmp byte [mario_form], 1
    jne .check_right_bottom
    push dx
    add dx, 15                      ; Midpoint sample Y = top_y + 16
    call CheckPointSolid
    pop dx
    jc .resolve_right_wall

.check_right_bottom:
    push dx
    mov dx, si                      ; Sample bottom-right corner
    call CheckPointSolid
    pop dx
    jnc .step_jump_and_gravity

.resolve_right_wall:
    ; Snap flush to left face of collided tile: tile_left_x - 16
    and bx, 0FFF0h                  ; Tile left edge in pixels
    sub bx, MARIO_HITBOX_W          ; Flush Mario left_x
    shl bx, 4
    mov [mario_world_x], bx
    mov word [mario_vx], 0
    jmp .step_jump_and_gravity

.check_left_wall:
    ; Sample left edge (BX) at top_y+1 (DX), waist (Super), and bottom_y (SI)
    call CheckPointSolid
    jc .resolve_left_wall

    cmp byte [mario_form], 1
    jne .check_left_bottom
    push dx
    add dx, 15                      ; Midpoint sample Y = top_y + 16
    call CheckPointSolid
    pop dx
    jc .resolve_left_wall

.check_left_bottom:
    push dx
    mov dx, si                      ; Sample bottom-left corner
    call CheckPointSolid
    pop dx
    jnc .step_jump_and_gravity

.resolve_left_wall:
    ; Snap flush to right face of collided tile: tile_left_x + 16
    and bx, 0FFF0h
    add bx, TILE_SIZE
    shl bx, 4
    mov [mario_world_x], bx
    mov word [mario_vx], 0

    ; ==========================================================================
    ; STEP 3: JUMP INITIATION, VARIABLE JUMP CUT-OFF, & GRAVITY
    ; ==========================================================================
.step_jump_and_gravity:
    mov al, [key_states + KEY_SPACE]

    ; Check for new jump press while standing on ground
    cmp al, 1
    jne .space_released
    cmp byte [mario_on_ground], 1
    jne .apply_gravity
    cmp byte [mario_jump_held], 0
    jne .apply_gravity

    ; Start jump!
    mov word [mario_vy], PHYS_JUMP_START  ; -5.5 px/frame (0FA80h)
    mov byte [mario_on_ground], 0
    mov byte [mario_jump_held], 1
    jmp .apply_gravity

.space_released:
    mov byte [mario_jump_held], 0   ; Allow next jump once landed

    ; Variable jump height: if moving upward faster than -2.0 px/frame (0FE00h),
    ; clamp upward velocity to PHYS_JUMP_CUTOFF when Spacebar is released early
    mov ax, [mario_vy]
    cmp ax, PHYS_JUMP_CUTOFF        ; Signed compare (both negative)
    jge .apply_gravity
    mov word [mario_vy], PHYS_JUMP_CUTOFF

.apply_gravity:
    mov ax, [mario_vy]
    add ax, PHYS_GRAVITY            ; vy += 0.25 px/frame (0040h)
    cmp ax, PHYS_MAX_FALL           ; Clamp terminal fall speed to +4.0 px/frame (0400h)
    jle .store_vy
    mov ax, PHYS_MAX_FALL
.store_vy:
    mov [mario_vy], ax

    ; ==========================================================================
    ; STEP 4: VERTICAL MOVEMENT, SINGLE-AXIS Y COLLISION, & PIT DEATH
    ; ==========================================================================
    mov ax, [mario_world_y]
    add ax, [mario_vy]              ; Candidate new 12.4 world_y
    mov [mario_world_y], ax

    ; Extract whole-pixel coordinates for vertical collision
    mov bx, [mario_world_x]
    sar bx, 4                       ; BX = left_x
    add bx, 2                       ; Left sample X = left_x + 2 (2px inset)

    mov si, bx
    add si, MARIO_HITBOX_W - 5      ; Right sample X = left_x + 13 (2px inset)

    mov dx, [mario_world_y]
    sar dx, 4                       ; DX = top_y (signed)

    ; Check Pit Death (whole-pixel Y >= 192)
    cmp dx, PIT_DEATH_Y
    jl .check_vertical_dir
    mov byte [mario_dead_flag], 1
    jmp .physics_exit

.check_vertical_dir:
    cmp word [mario_vy], 0
    jl .check_ceiling
    jmp .check_floor

.check_ceiling:
    ; Moving upward: sample top_y (DX) at left_sample (BX) and right_sample (SI)
    cmp dx, 0
    jl .physics_exit_near           ; Above top screen edge, allow arc

    call CheckPointSolid
    jc .resolve_ceiling

    push bx
    mov bx, si
    call CheckPointSolid
    pop bx
    jnc .physics_exit_near

.resolve_ceiling:
    ; Head-bump reaction: snap Mario's top edge below the hit tile and zero vy
    and dx, 0FFF0h                  ; Tile top Y
    add dx, TILE_SIZE               ; Tile bottom Y
    shl dx, 4
    mov [mario_world_y], dx
    mov word [mario_vy], 0

    ; Calculate block coordinates directly above center of Mario's head
    mov ax, [mario_world_x]
    sar ax, 4
    add ax, 8                       ; Center X of Mario (world pixels)

    mov bx, [mario_world_y]
    sar bx, 4
    dec bx                          ; 1 pixel above Mario's top edge

    push ax                         ; Arg 1: World X
    push bx                         ; Arg 2: World Y
    call TriggerBlockAt             ; Breaks brick or bumps '?' block
.physics_exit_near:
    jmp .physics_exit
.check_floor:
    ; Moving downward or standing: compute foot_y = top_y + height
    add dx, MARIO_H_SMALL
    cmp byte [mario_form], 1
    jne .floor_y_ready
    add dx, 16
.floor_y_ready:
    ; Check pit death at feet if top_y < 192
    cmp dx, PIT_DEATH_Y
    jge .airborne_state

    call CheckPointSolid
    jc .resolve_floor

    push bx
    mov bx, si
    call CheckPointSolid
    pop bx
    jc .resolve_floor

.airborne_state:
    mov byte [mario_on_ground], 0
    jmp .physics_exit

.resolve_floor:
    ; Snap feet cleanly onto top surface of floor tile
    and dx, 0FFF0h                  ; Floor tile top Y
    sub dx, MARIO_H_SMALL
    cmp byte [mario_form], 1
    jne .snap_mario_y
    sub dx, 16
.snap_mario_y:
    shl dx, 4
    mov [mario_world_y], dx
    mov word [mario_vy], 0
    mov byte [mario_on_ground], 1
    mov byte [mario_stomp_chain], 0 ; Reset stomp combo on landing

.physics_exit:
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret
; -------------------------------------------------------------------------
; DrawMarioAnimated: Selects sprite & flip/blink flags and draws Mario
; -------------------------------------------------------------------------
; -------------------------------------------------------------------------
; DrawMarioAnimated: Selects sprite & flip/blink flags and draws Mario
; -------------------------------------------------------------------------
DrawMarioAnimated:
    push ax
    push bx
    push cx
    push dx
    push si

    ; Update facing direction from horizontal velocity
    mov ax, [mario_vx]
    cmp ax, 0
    jg .face_right
    jl .face_left
    jmp .select_sprite
.face_right:
    mov byte [mario_facing], 0
    jmp .select_sprite
.face_left:
    mov byte [mario_facing], 1

.select_sprite:
    ; Determine if Small or Super Mario
    cmp byte [mario_form], 1
    je .super_sprites

    ; --- SMALL MARIO SPRITES ---
    cmp byte [mario_on_ground], 0
    je .small_jump
    cmp word [mario_vx], 0
    je .small_stand

    ; Running animation toggle every 3 frames (at 18.2 FPS)
    inc byte [mario_anim_timer]
    cmp byte [mario_anim_timer], 3
    jb .small_check_frame
    mov byte [mario_anim_timer], 0
    xor byte [mario_anim_frame], 1
.small_check_frame:
    cmp byte [mario_anim_frame], 0
    je .small_stand
    mov si, spr_mario_small_run
    jmp .build_flags

.small_stand:
    mov si, spr_mario_small_stand
    jmp .build_flags
.small_jump:
    mov si, spr_mario_small_jump
    jmp .build_flags

    ; --- SUPER MARIO SPRITES ---
.super_sprites:
    cmp byte [mario_on_ground], 0
    je .super_jump
    cmp word [mario_vx], 0
    je .super_stand

    inc byte [mario_anim_timer]
    cmp byte [mario_anim_timer], 3
    jb .super_check_frame
    mov byte [mario_anim_timer], 0
    xor byte [mario_anim_frame], 1
.super_check_frame:
    cmp byte [mario_anim_frame], 0
    je .super_stand
    mov si, spr_mario_super_run
    jmp .build_flags

.super_stand:
    mov si, spr_mario_super_stand
    jmp .build_flags
.super_jump:
    mov si, spr_mario_super_jump

.build_flags:
    xor cx, cx
    cmp byte [mario_facing], 1
    jne .check_tall
    or cx, SPR_FLAG_FLIP_H

.check_tall:
    cmp byte [mario_form], 1
    jne .check_invuln
    or cx, SPR_FLAG_TALL

.check_invuln:
    cmp byte [mario_invuln_timer], 0
    je .do_draw
    or cx, SPR_FLAG_BLINK

.do_draw:
    ; Screen X = (mario_world_x >> 4) - camera_x
    mov ax, [mario_world_x]
    sar ax, 4
    sub ax, [camera_x]

    ; Screen Y = (mario_world_y >> 4)
    mov bx, [mario_world_y]
    sar bx, 4

    push ax
    push bx
    push si
    push cx
    call DrawSprite

    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret
    ; ==============================================================================
; MODULE 11: ENEMY AI, SHELL MECHANICS & ENTITY COLLISIONS
; Author: Amna (Phase 4 - Step 2)
; ==============================================================================

; Procedure: InitLevelEnemies
; Purpose:   Copies initial level enemy spawns into active enemy_table.
InitLevelEnemies:
    push ax
    push cx
    push si
    push di
    push ds
    push es

    mov ax, cs
    mov ds, ax
    mov es, ax
    cld

    mov si, initial_enemies_data
    mov di, enemy_table
    mov cx, MAX_ACTIVE_ENEMIES * ENEMY_REC_SIZE
    rep movsb

    pop es
    pop ds
    pop di
    pop si
    pop cx
    pop ax
    ret

; Procedure: AddScore32
; Purpose:   Adds 16-bit unsigned points [bp+4] to 32-bit score (clamped at 999,999).
AddScore32:
    push bp
    mov bp, sp
    push ax

    mov ax, [bp+4]
    add [score_low], ax
    adc word [score_high], 0

    ; Clamp at 999,999 (000F:423Fh)
    cmp word [score_high], 000Fh
    jb .score_ok
    ja .clamp_max
    cmp word [score_low], 423Fh
    jbe .score_ok
.clamp_max:
    mov word [score_high], 000Fh
    mov word [score_low], 423Fh
.score_ok:
    pop ax
    pop bp
    ret 2

; Procedure: UpdateEnemies
; Purpose:   Updates AI, wall/ledge turning, gravity, timers, and shell kills.
UpdateEnemies:
    push ax
    push bx
    push cx
    push dx
    push si
    push di

    mov si, enemy_table
    mov cx, MAX_ACTIVE_ENEMIES

.enemy_loop:
    cmp byte [si + 0], ETYPE_NONE
    jne .enemy_is_active
    jmp .next_enemy
.enemy_is_active:

    ; Whole-pixel World X
    mov ax, [si + 4]
    sar ax, 4               ; AX = signed pixel world_x

    ; Despawn if > 32px left of camera
    mov dx, [camera_x]
    sub dx, 32
    cmp ax, dx
    jl .despawn_enemy

    ; Activate when within 1 tile (16px) of right screen edge
    cmp byte [si + 1], ESTATE_INACTIVE
    jne .check_flat

    mov dx, [camera_x]
    add dx, SCREEN_WIDTH + TILE_SIZE
    cmp ax, dx
    jle .enemy_in_activation_range
    jmp .next_enemy
.enemy_in_activation_range:

    mov byte [si + 1], ESTATE_WALKING
    mov byte [si + 2], DIR_LEFT
    cmp byte [si + 0], ETYPE_GOOMBA
    je .init_goomba_spd
    mov word [si + 8], -KOOPA_SPEED
    jmp .next_enemy
.init_goomba_spd:
    mov word [si + 8], -GOOMBA_SPEED
    jmp .next_enemy

.check_flat:
    cmp byte [si + 1], ESTATE_FLAT
    jne .check_grace
    dec byte [si + 3]
    jz .despawn_enemy
    jmp .next_enemy
.despawn_enemy:
    mov byte [si + 0], ETYPE_NONE
    jmp .next_enemy

.check_grace:
    cmp byte [si + 3], 0
    je .move_horiz
    dec byte [si + 3]

.move_horiz:
    cmp byte [si + 1], ESTATE_SHELL_IDLE
    je .apply_grav

    mov ax, [si + 8]
    add [si + 4], ax                ; x_fp += vx_fp

    mov bx, [si + 4]
    sar bx, 4                       ; BX = pixel X

    mov dx, [si + 6]
    sar dx, 4                       ; DX = pixel Y

    cmp byte [si + 2], DIR_LEFT
    je .check_left

    ; Moving Right: wall check at (X + 16, Y + 8)
    add bx, 16
    add dx, 8
    push bx
    push dx
    call GetTile
    call IsTileSolid
    jc .flip_dir

    ; Walking Koopa ledge check at (X + 16, Y + 17)
    cmp byte [si + 0], ETYPE_KOOPA
    jne .apply_grav
    cmp byte [si + 1], ESTATE_WALKING
    jne .apply_grav

    add dx, 9
    push bx
    push dx
    call GetTile
    call IsTileSolid
    jnc .flip_dir
    jmp .apply_grav

.check_left:
    dec bx
    add dx, 8
    push bx
    push dx
    call GetTile
    call IsTileSolid
    jc .flip_dir

    cmp byte [si + 0], ETYPE_KOOPA
    jne .apply_grav
    cmp byte [si + 1], ESTATE_WALKING
    jne .apply_grav

    add dx, 9
    push bx
    push dx
    call GetTile
    call IsTileSolid
    jnc .flip_dir
    jmp .apply_grav

.flip_dir:
    neg byte [si + 2]
    neg word [si + 8]

.apply_grav:
    mov ax, [si + 10]
    add ax, PHYS_GRAVITY
    cmp ax, PHYS_MAX_FALL
    jle .save_vy
    mov ax, PHYS_MAX_FALL
.save_vy:
    mov [si + 10], ax
    add [si + 6], ax                ; y_fp += vy_fp

   mov dx, [si + 6]
    sar dx, 4
    cmp dx, PIT_DEATH_Y
    jl .check_enemy_floor
    jmp .despawn_enemy

.check_enemy_floor:
    ; Floor check at (X + 8, Y + 16)
    mov bx, [si + 4]
    sar bx, 4
    add bx, 8
    add dx, 16
    push bx
    push dx
    call GetTile
    call IsTileSolid
    jnc .pair_collisions

    and dx, 0FFF0h
    sub dx, 16
    shl dx, 4
    mov [si + 6], dx
    mov word [si + 10], 0

.pair_collisions:
    call CheckEnemyVsEnemy

.next_enemy:
    add si, ENEMY_REC_SIZE
    dec cx
    jnz .enemy_loop

    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; Procedure: CheckEnemyVsEnemy
; Purpose:   Handles sliding shell kills (+500) and walker-to-walker bouncing.
CheckEnemyVsEnemy:
    push ax
    push bx
    push cx
    push dx
    push di

    mov di, si
    add di, ENEMY_REC_SIZE

.pair_loop:
    cmp di, enemy_table + (MAX_ACTIVE_ENEMIES * ENEMY_REC_SIZE)
    jge .done_pairs

    cmp byte [di + 0], ETYPE_NONE
    je .next_pair
    cmp byte [di + 1], ESTATE_INACTIVE
    je .next_pair
    cmp byte [di + 1], ESTATE_FLAT
    je .next_pair

    mov ax, [si + 4]
    sar ax, 4
    mov bx, [si + 6]
    sar bx, 4

    mov cx, [di + 4]
    sar cx, 4
    mov dx, [di + 6]
    sar dx, 4

    push 16
    push 16
    push dx
    push cx
    push 16
    push 16
    push bx
    push ax
    call CheckAABB
    jnc .next_pair

    cmp byte [si + 1], ESTATE_SHELL_SLIDE
    jne .check_di_slide
    mov byte [di + 0], ETYPE_NONE
    push 500
    call AddScore32
    jmp .next_pair

.check_di_slide:
    cmp byte [di + 1], ESTATE_SHELL_SLIDE
    jne .bounce_walkers
    mov byte [si + 0], ETYPE_NONE
    push 500
    call AddScore32
    jmp .done_pairs

.bounce_walkers:
    neg byte [si + 2]
    neg word [si + 8]
    neg byte [di + 2]
    neg word [di + 8]

.next_pair:
    add di, ENEMY_REC_SIZE
    jmp .pair_loop

.done_pairs:
    pop di
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; Procedure: CheckAABB
; Purpose:   Rectangle overlap check. Returns CF=1 on overlap.
CheckAABB:
    push bp
    mov bp, sp
    push ax

    mov ax, [bp+12]
    add ax, [bp+16]
    cmp [bp+4], ax
    jge .no_hit

    mov ax, [bp+4]
    add ax, [bp+8]
    cmp ax, [bp+12]
    jle .no_hit

    mov ax, [bp+14]
    add ax, [bp+18]
    cmp [bp+6], ax
    jge .no_hit

    mov ax, [bp+6]
    add ax, [bp+10]
    cmp ax, [bp+14]
    jle .no_hit

    stc
    jmp .exit_aabb
.no_hit:
    clc
.exit_aabb:
    pop ax
    pop bp
    ret 16

; Procedure: ResolveMarioEnemies
; Purpose:   Checks Mario hitbox against active enemies (stomps, kicks, damage).
ResolveMarioEnemies:
    push ax
    push bx
    push cx
    push dx
    push si
    push di

    ; Decrement invulnerability timer if active
    cmp byte [mario_invuln_timer], 0
    je .prep_mario_box
    dec byte [mario_invuln_timer]

.prep_mario_box:
    mov ax, [mario_world_x]
    sar ax, 4
    add ax, 2                       ; Centered 12px hitbox X

    mov bx, [mario_world_y]
    sar bx, 4                       ; Hitbox Y

    mov dx, MARIO_H_SMALL
    cmp byte [mario_form], 1
    jne .scan_enemies
    mov dx, MARIO_H_SUPER

.scan_enemies:
    mov si, enemy_table
    mov cx, MAX_ACTIVE_ENEMIES

.loop_enemies:
    cmp byte [si + 0], ETYPE_NONE
    jne .check_not_none
    jmp .next_slot

.check_not_none:
    cmp byte [si + 1], ESTATE_INACTIVE
    jne .check_not_inactive
    jmp .next_slot

.check_not_inactive:
    cmp byte [si + 1], ESTATE_FLAT
    jne .check_not_flat
    jmp .next_slot

.check_not_flat:

    push ax
    push bx
    mov ax, [si + 4]
    sar ax, 4                       ; Enemy X
    mov bx, [si + 6]
    sar bx, 4                       ; Enemy Y

    mov di, sp
    push 16
    push 16
    push bx
    push ax
    push dx
    push 12
    push word [di]
    push word [di + 2]
    call CheckAABB
    pop bx
    pop ax
    jnc .next_slot_near

    ; 1. Stationary shell kick
    cmp byte [si + 1], ESTATE_SHELL_IDLE
    je .kick_shell

    ; 2. Stomp test (falling + prev feet <= enemy_y + 8)
    cmp word [mario_vy], 0
    jle .hurt_check

    push ax
    mov ax, [si + 6]
    sar ax, 4
    add ax, 8
    cmp [mario_prev_feet_y], ax
    pop ax
    jg .hurt_check

    call HandleStomp
    jmp .next_slot

.kick_shell:
    mov byte [si + 1], ESTATE_SHELL_SLIDE
    mov byte [si + 3], SHELL_GRACE_TICKS

    push ax
    push bx
    add ax, 6
    mov bx, [si + 4]
    sar bx, 4
    add bx, 8
    cmp ax, bx
    pop bx
    pop ax
    jl .kick_right

    mov byte [si + 2], DIR_LEFT
    mov word [si + 8], -SHELL_SPEED
    jmp .kick_pts
.kick_right:
    mov byte [si + 2], DIR_RIGHT
    mov word [si + 8], SHELL_SPEED
.kick_pts:
    push 400
    call AddScore32
    jmp .next_slot

.hurt_check:
    cmp byte [mario_invuln_timer], 0
    jg .next_slot_near

    cmp byte [si + 1], ESTATE_SHELL_SLIDE
    jne .do_damage
    cmp byte [si + 3], 0
    jg .next_slot_near
    jmp .do_damage

.next_slot_near:
    jmp .next_slot

.do_damage:
    cmp byte [mario_hp], HP_SUPER
    je .shrink_to_small

    mov byte [mario_hp], 0
    mov byte [mario_dead_flag], 1
    jmp .done_enemies

.shrink_to_small:
    mov byte [mario_hp], HP_SMALL
    mov byte [mario_form], 0
    mov byte [mario_invuln_timer], INVULN_TIME_TICKS
    add word [mario_world_y], 0100h ; Keep feet fixed (+16px in 12.4)
    jmp .done_enemies

.next_slot:
    mov dx, MARIO_H_SMALL
    cmp byte [mario_form], 1
    jne .inc_slot
    mov dx, MARIO_H_SUPER
.inc_slot:
    add si, ENEMY_REC_SIZE
    dec cx
    jnz .loop_enemies

.done_enemies:
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; Procedure: HandleStomp
; Purpose:   Flattens Goomba or turns Koopa into shell, bounces Mario, adds points.
HandleStomp:
    push ax
    push bx

    cmp byte [si + 0], ETYPE_GOOMBA
    je .flatten_goomba

    mov byte [si + 1], ESTATE_SHELL_IDLE
    mov word [si + 8], 0
    mov byte [si + 3], SHELL_GRACE_TICKS
    jmp .bounce

.flatten_goomba:
    mov byte [si + 1], ESTATE_FLAT
    mov word [si + 8], 0
    mov byte [si + 3], FLAT_TIME_TICKS

.bounce:
    mov word [mario_vy], PHYS_STOMP_BOUNCE
    cmp byte [key_states + KEY_SPACE], 1
    jne .chain_score
    mov word [mario_vy], PHYS_STOMP_HIGH

.chain_score:
    inc byte [mario_stomp_chain]
    xor bh, bh
    mov bl, [mario_stomp_chain]
    cmp bl, 11
    jge .extra_life

    dec bl
    shl bl, 1
    mov ax, [stomp_points_table + bx]
    push ax
    call AddScore32
    jmp .stomp_done

.extra_life:
    cmp byte [lives], MAX_LIVES
    jge .stomp_done
    inc byte [lives]

.stomp_done:
    pop bx
    pop ax
    ret

; Procedure: DrawEnemies
; Purpose:   Renders all visible active enemies into the off-screen buffer.
DrawEnemies:
    push ax
    push bx
    push cx
    push si

    mov si, enemy_table
    mov cx, MAX_ACTIVE_ENEMIES

.draw_loop:
    cmp byte [si + 0], ETYPE_NONE
    je .next_draw

    ; Convert world_x to screen_x
    mov ax, [si + 4]
    sar ax, 4
    push ax
    call WorldToScreenX             ; AX = screen_x, CF = 1 if culled
    jc .next_draw

    push ax                         ; Param 1: screen_x

    mov ax, [si + 6]
    sar ax, 4
    push ax                         ; Param 2: screen_y

    ; Pick sprite bitmap based on type & state
    cmp byte [si + 0], ETYPE_GOOMBA
    jne .pick_koopa_spr
    cmp byte [si + 1], ESTATE_FLAT
    je .push_flat_spr
    push spr_goomba_walk
    jmp .pick_flags
.push_flat_spr:
    push spr_goomba_flat
    jmp .pick_flags

.pick_koopa_spr:
    cmp byte [si + 1], ESTATE_WALKING
    je .push_koopa_walk
    push spr_koopa_shell
    jmp .pick_flags
.push_koopa_walk:
    push spr_koopa_walk

.pick_flags:
    xor ax, ax
    cmp byte [si + 2], DIR_RIGHT    ; Sprites face left by default; flip if moving right
    jne .push_enemy_flags
    or ax, SPR_FLAG_FLIP_H
.push_enemy_flags:
    push ax                         ; Param 4: flags
    call DrawSprite

.next_draw:
    add si, ENEMY_REC_SIZE
    dec cx
    jnz .draw_loop

    pop si
    pop cx
    pop bx
    pop ax
    ret
;Module 8: Timer & Game Clock Variables
old_timer_off       dw  0000h       ; Original BIOS INT 08h offset
old_timer_seg       dw  0000h       ; Original BIOS INT 08h segment
timer_hooked        db  0           ; 1 = Custom INT 08h active, 0 = Restored
timer_ticks         dw  0000h       ; Monotonic tick counter incremented by TimerISR
last_frame_tick     dw  0000h       ; Last processed tick for FPS synchronization
sec_tick_accum      db  0           ; Sub-second tick counter (0..18)
sec_leap_count      db  0           ; 5-second leap counter for 18.2 Hz precision

;Module 9 & 10: Physics & Collision State Variables
mario_facing_dir    db  0           ; 0 = Facing Right, 1 = Facing Left
mario_jump_held     db  0           ; 1 = Jump button held from current takeoff
mario_dead_flag     db  0           ; 1 = Pit death triggered (y >= 192)
;Module 11: Enemy & Stomp Variables (Phase 4 - Step 2)
mario_prev_feet_y   dw  0000h       ; Mario's feet Y from previous frame

stomp_points_table:
    dw 100, 200, 400, 500, 800, 1000, 2000, 4000, 5000, 8000

enemy_table:
    times (MAX_ACTIVE_ENEMIES * ENEMY_REC_SIZE) db 0

; Initial level placement (4 Goombas + 2 Koopas on row 9 = Y 144 / 0900h)
; Format: type, state, dir, timer, x_fp, y_fp, vx_fp, vy_fp
initial_enemies_data:
    db ETYPE_GOOMBA, ESTATE_INACTIVE, DIR_LEFT, 0
    dw 0A00h, 0900h, 0, 0           ; X = 160 px (Col 10)
    db ETYPE_GOOMBA, ESTATE_INACTIVE, DIR_LEFT, 0
    dw 0C00h, 0900h, 0, 0           ; X = 192 px (Col 12)
    db ETYPE_GOOMBA, ESTATE_INACTIVE, DIR_LEFT, 0
    dw 0D80h, 0900h, 0, 0           ; X = 216 px (Col 13.5)
    db ETYPE_KOOPA,  ESTATE_INACTIVE, DIR_LEFT, 0
    dw 0F00h, 0900h, 0, 0           ; X = 240 px (Col 15)
    times (4 * ENEMY_REC_SIZE) db 0 ; 4 unused slots
; ==============================================================================
; MODULE 12 & MODULE 13: BLOCKS, POWER-UPS, SCORING & HUD
; Author: Talia (Phase 4 - Step 3)
; ==============================================================================

; Scoring & Power-Up Constants
SCORE_COIN          equ 200         ; Points for map coin or ?-block coin
SCORE_BRICK         equ 50          ; Points for Super Mario breaking a brick
SCORE_MUSHROOM      equ 1000        ; Points for collecting a Super Mushroom
MAX_SCORE_LOW       equ 423Fh       ; Low word of 999,999 (000F423Fh)
MAX_SCORE_HIGH      equ 000Fh       ; High word of 999,999 (000F423Fh)
MUSHROOM_SPEED      equ 0010h       ; Mushroom horizontal speed (1.0 px/frame in 12.4)
COLOR_HEART_EMPTY   equ 16h         ; Dark gray for empty health heart
COLOR_HUD_GOLD      equ 2Ch         ; Gold/yellow for HUD labels

; Active Mushroom Entity Data
mush_active         db  0           ; 1 = Mushroom currently active in world, 0 = None
mush_world_x        dw  0000h       ; World X in 12.4 fixed-point
mush_world_y        dw  0000h       ; World Y in 12.4 fixed-point
mush_vx             dw  0000h       ; Horizontal velocity in 12.4 fixed-point
mush_vy             dw  0000h       ; Vertical velocity in 12.4 fixed-point

; ------------------------------------------------------------------------------
; Minimal 8x8 Bitmap Font for HUD (Digits 0-9 + Letters A,C,D,E,H,I,L,M,N,O,R,S,T,V,W,X,-)
; Each character is 8 bytes (1 byte per row, MSB = leftmost pixel).
; ------------------------------------------------------------------------------
hud_font_digits:
    ; '0'..'9' (indices 0..9)
    db 3Ch,66h,6Eh,76h,66h,66h,3Ch,00h ; 0
    db 18h,38h,18h,18h,18h,18h,7Eh,00h ; 1
    db 3Ch,66h,06h,1Ch,30h,60h,7Eh,00h ; 2
    db 3Ch,66h,06h,1Ch,06h,66h,3Ch,00h ; 3
    db 0Ch,1Ch,3Ch,6Ch,7Eh,0Ch,0Ch,00h ; 4
    db 7Eh,60h,7Ch,06h,06h,66h,3Ch,00h ; 5
    db 3Ch,60h,7Ch,66h,66h,66h,3Ch,00h ; 6
    db 7Eh,06h,0Ch,18h,30h,30h,30h,00h ; 7
    db 3Ch,66h,66h,3Ch,66h,66h,3Ch,00h ; 8
    db 3Ch,66h,66h,3Eh,06h,66h,3Ch,00h ; 9

hud_font_letters:
    db 3Ch,66h,60h,3Ch,06h,66h,3Ch,00h ; 0: 'S'
    db 3Ch,66h,60h,60h,60h,66h,3Ch,00h ; 1: 'C'
    db 3Ch,66h,66h,66h,66h,66h,3Ch,00h ; 2: 'O'
    db 7Ch,66h,66h,7Ch,6Ch,66h,66h,00h ; 3: 'R'
    db 7Eh,60h,60h,7Ch,60h,60h,7Eh,00h ; 4: 'E'
    db 3Ch,18h,18h,18h,18h,18h,3Ch,00h ; 5: 'I'
    db 66h,76h,7Eh,6Eh,66h,66h,66h,00h ; 6: 'N'
    db 66h,66h,66h,66h,7Eh,7Eh,66h,00h ; 7: 'W'
    db 60h,60h,60h,60h,60h,60h,7Eh,00h ; 8: 'L'
    db 78h,6Ch,66h,66h,66h,6Ch,78h,00h ; 9: 'D'
    db 7Eh,18h,18h,18h,18h,18h,18h,00h ; 10: 'T'
    db 66h,7Eh,7Eh,66h,66h,66h,66h,00h ; 11: 'M'
    db 66h,66h,66h,66h,66h,3Ch,18h,00h ; 12: 'V'
    db 66h,66h,66h,7Eh,66h,66h,66h,00h ; 13: 'H'
    db 18h,3Ch,66h,66h,7Eh,66h,66h,00h ; 14: 'A'
    db 66h,66h,3Ch,18h,3Ch,66h,66h,00h ; 15: 'X'
    db 00h,00h,00h,7Eh,00h,00h,00h,00h ; 16: '-'

; ==============================================================================
; SECTION A: SCORING & COIN MANAGEMENT (32-BIT ARITHMETIC)
; ==============================================================================

; Procedure: AddScore
; Purpose:   Adds a 16-bit unsigned point value to the 32-bit score
;            (score_high:score_low) using ADD/ADC and clamps at 999,999.
; Inputs:    Stack parameter:
;              [bp+4] = points (16-bit unsigned integer)
; Outputs:   Updates [score_low] and [score_high]
; Registers: Preserves ALL (cleans 2 bytes from stack)
AddScore:
    push bp
    mov bp, sp
    push ax

    mov ax, [bp+4]                  ; AX = points to add
    add [score_low], ax             ; Add to lower 16 bits
    adc word [score_high], 0        ; Propagate carry into upper 16 bits

    ; Clamp score to MAX_SCORE (000F:423Fh = 999,999)
    cmp word [score_high], MAX_SCORE_HIGH
    jb .score_ok
    ja .clamp_score
    cmp word [score_low], MAX_SCORE_LOW
    jbe .score_ok

.clamp_score:
    mov word [score_high], MAX_SCORE_HIGH
    mov word [score_low], MAX_SCORE_LOW

.score_ok:
    pop ax
    pop bp
    ret 2

; Procedure: AddCoin
; Purpose:   Increments coin counter by 1. When coins reach 100, resets coins
;            to 0 and awards +1 extra life (clamped at MAX_LIVES = 99).
; Inputs:    None
; Outputs:   Updates [coins] and potentially [lives]
; Registers: Preserves ALL
AddCoin:
    push ax

    inc byte [coins]
    cmp byte [coins], 100
    jb .coin_done

    ; 100 coins collected -> reset to 0 and grant 1-UP
    mov byte [coins], 0
    cmp byte [lives], MAX_LIVES
    jae .coin_done
    inc byte [lives]

.coin_done:
    pop ax
    ret

; ==============================================================================
; SECTION B: INTERACTIVE BLOCKS & MAP COIN COLLECTION (MODULE 12)
; ==============================================================================

; Procedure: TriggerBlockAt
; Purpose:   Called when Mario's head hits a solid tile from below at world
;            pixel coordinates (px, py). Updates level_map_work and awards
;            points, coins, or spawns a Mushroom per Section 5.9.
; Inputs:    Stack parameters:
;              [bp+6] = px (world X in whole pixels, horizontal center of head)
;              [bp+4] = py (world Y in whole pixels, tile above head)
; Outputs:   Modifies [level_map_work], score, coins, or spawns Mushroom
; Registers: Preserves ALL (cleans 4 bytes from stack)
TriggerBlockAt:
    push bp
    mov bp, sp
    push ax
    push bx
    push cx
    push dx
    push si

mov ax, [bp+6]                  ; AX = px
    cmp ax, LEVEL_WIDTH_PX
    jae .trigger_done_near

    mov bx, [bp+4]                  ; BX = py
    cmp bx, 192
    jae .trigger_done_near

    ; Convert pixel coordinates to tile_col (AX) and tile_row (BX)
    shr ax, 4                       ; AX = tile_col (0..59)
    shr bx, 4                       ; BX = tile_row (0..11)

    ; Compute map array offset: SI = (row * 60) + col
    mov si, bx
    shl si, 6                       ; row * 64
    mov cx, bx
    shl cx, 2                       ; row * 4
    sub si, cx                      ; row * 60
    add si, ax                      ; SI = offset in level_map_work

    mov dl, [level_map_work + si]   ; DL = tile code at hit location

    ; Case 1: Brick block (TILE_BRICK = 02h)
    cmp dl, TILE_BRICK
    jne .check_qblock_coin
    cmp byte [mario_form], 1        ; Only Super Mario (form = 1) breaks bricks
    jne .trigger_done_near          ; Small Mario just bumps it (no points)
    mov byte [level_map_work + si], TILE_SKY
    push SCORE_BRICK                ; +50 points
    call AddScore
    jmp .trigger_done

.check_qblock_coin:
    ; Case 2: '?' Block with Coin (TILE_QBLOCK_COIN = 03h)
    cmp dl, TILE_QBLOCK_COIN
    jne .check_qblock_mush
    mov byte [level_map_work + si], TILE_EMPTY_BLOCK
    push SCORE_COIN                 ; +200 points
    call AddScore
    call AddCoin                    ; coins + 1
    jmp .trigger_done

.trigger_done_near:
    jmp .trigger_done

.check_qblock_mush:
    ; Case 3: '?' Block with Mushroom (TILE_QBLOCK_MUSH = 04h)
    cmp dl, TILE_QBLOCK_MUSH
    jne .trigger_done
    mov byte [level_map_work + si], TILE_EMPTY_BLOCK

    ; Spawn Mushroom one tile above the hit block: world_x = col*16, world_y = (row-1)*16
    shl ax, 4                       ; AX = block world_x
    push ax
    dec bx                          ; row - 1 (above block)
    shl bx, 4                       ; BX = spawn world_y
    push bx
    call SpawnMushroom

.trigger_done:
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    pop bp
    ret 4

; Procedure: CheckMapCoinCollect
; Purpose:   Checks if Mario overlaps any non-solid TILE_COIN (0Bh) on the
;            working map. Collects the coin (+200 pts, coins +1, tile -> sky).
; Inputs:    Reads [mario_world_x], [mario_world_y], [mario_form]
; Outputs:   Clears collected coin tiles in [level_map_work] and updates score
; Registers: Preserves ALL
CheckMapCoinCollect:
    push ax
    push bx
    push cx
    push dx
    push si

    ; Get Mario's whole-pixel bounding box
    mov ax, [mario_world_x]
    sar ax, 4                       ; AX = left_x
    add ax, 2                       ; Inner hitbox left (left_x + 2)

    mov bx, [mario_world_y]
    sar bx, 4                       ; BX = top_y

    ; Determine height (16 for Small, 32 for Super)
    mov dx, 15
    cmp byte [mario_form], 1
    jne .coin_sample_points
    mov dx, 31

.coin_sample_points:
    ; Sample 4 corners of Mario's hitbox: (left, top), (right, top), (left, bottom), (right, bottom)
    ; Point 1: (left_x + 2, top_y + 2)
    push ax
    mov cx, bx
    add cx, 2
    push cx
    call .collect_if_coin

    ; Point 2: (left_x + 13, top_y + 2)
    mov cx, ax
    add cx, 11
    push cx
    mov cx, bx
    add cx, 2
    push cx
    call .collect_if_coin

    ; Point 3: (left_x + 2, top_y + height - 2)
    push ax
    mov cx, bx
    add cx, dx
    sub cx, 2
    push cx
    call .collect_if_coin

    ; Point 4: (left_x + 13, top_y + height - 2)
    mov cx, ax
    add cx, 11
    push cx
    mov cx, bx
    add cx, dx
    sub cx, 2
    push cx
    call .collect_if_coin

    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; Helper sub-routine for CheckMapCoinCollect: [bp+6]=px, [bp+4]=py
.collect_if_coin:
    push bp
    mov bp, sp
    push ax
    push bx
    push cx
    push si

    mov ax, [bp+6]
    cmp ax, LEVEL_WIDTH_PX
    jae .cic_exit
    mov bx, [bp+4]
    cmp bx, 192
    jae .cic_exit

    shr ax, 4                       ; col
    shr bx, 4                       ; row

    mov si, bx
    shl si, 6
    mov cx, bx
    shl cx, 2
    sub si, cx
    add si, ax

    cmp byte [level_map_work + si], TILE_COIN
    jne .cic_exit

    mov byte [level_map_work + si], TILE_SKY
    push SCORE_COIN
    call AddScore
    call AddCoin

.cic_exit:
    pop si
    pop cx
    pop bx
    pop ax
    pop bp
    ret 4

; ==============================================================================
; SECTION C: MUSHROOM POWER-UP ENTITY & TRANSFORMATION (MODULE 12)
; ==============================================================================

; Procedure: SpawnMushroom
; Purpose:   Initializes the Mushroom power-up at world pixel coordinates (wx, wy)
;            moving right at 1.0 px/frame.
; Inputs:    Stack parameters:
;              [bp+6] = wx (whole pixels)
;              [bp+4] = wy (whole pixels)
; Outputs:   Activates and positions Mushroom entity
; Registers: Preserves ALL (cleans 4 bytes from stack)
SpawnMushroom:
    push bp
    mov bp, sp
    push ax

    mov byte [mush_active], 1

    mov ax, [bp+6]
    shl ax, 4                       ; Convert whole pixels to 12.4 fixed-point
    mov [mush_world_x], ax

    mov ax, [bp+4]
    shl ax, 4
    mov [mush_world_y], ax

    mov word [mush_vx], MUSHROOM_SPEED  ; Moves right (+1.0 px/frame)
    mov word [mush_vy], 0000h

    pop ax
    pop bp
    ret 4

; Procedure: UpdateMushroom
; Purpose:   Updates Mushroom horizontal movement, wall turning, gravity, floor
;            collision, off-screen/pit removal, and Mario overlap power-up.
; Inputs:    Reads/updates mushroom state and Mario state
; Outputs:   Transforms Small Mario -> Super Mario (keeping feet fixed) on touch
; Registers: Preserves ALL
UpdateMushroom:
    push ax
    push bx
    push cx
    push dx

    cmp byte [mush_active], 1
    je .mush_is_active
    jmp .mush_done_near
.mush_is_active:
    ; 1. Horizontal movement + wall collision
    mov ax, [mush_world_x]
    add ax, [mush_vx]
    mov [mush_world_x], ax

    ; Check horizontal wall tile collision
    sar ax, 4                       ; AX = mush_px
    mov bx, [mush_world_y]
    sar bx, 4                       ; BX = mush_py
    add bx, 8                       ; Vertical midpoint of mushroom

    cmp word [mush_vx], 0
    jl .mush_check_left_wall

    ; Moving right: check right edge (mush_px + 15)
    mov cx, ax
    add cx, 15
    push cx
    push bx
    call GetTile
    call IsSolidTile
    jnc .mush_vertical
    ; Hit right wall: snap to tile edge and reverse velocity
    and word [mush_world_x], 0FF00h
    neg word [mush_vx]
    jmp .mush_vertical

.mush_check_left_wall:
    ; Moving left: check left edge (mush_px)
    push ax
    push bx
    call GetTile
    call IsSolidTile
    jnc .mush_vertical
    ; Hit left wall: snap right and reverse velocity
    add word [mush_world_x], 0100h
    and word [mush_world_x], 0FF00h
    neg word [mush_vx]

.mush_vertical:
    ; 2. Apply gravity and move vertically
    mov ax, [mush_vy]
    add ax, PHYS_GRAVITY
    cmp ax, PHYS_MAX_FALL
    jle .mush_apply_vy
    mov ax, PHYS_MAX_FALL
.mush_apply_vy:
    mov [mush_vy], ax
    add [mush_world_y], ax

    ; Check pit fall (y >= 192) or left off-screen (mush_px < camera_x - 32)
    mov bx, [mush_world_y]
    sar bx, 4                       ; BX = mush_py
    cmp bx, 192
    jb .mush_not_pit
    jmp .mush_despawn
.mush_not_pit:

    mov ax, [mush_world_x]
    sar ax, 4                       ; AX = mush_px
    mov cx, [camera_x]
    sub cx, 32
    jl .mush_check_floor
    cmp ax, cx
    jge .mush_not_left_of_camera
    jmp .mush_despawn
.mush_not_left_of_camera:

.mush_check_floor:
    ; Check floor below mushroom feet (mush_py + 16) at left+3 and right-3
    mov dx, bx
    add dx, 16                      ; Feet Y

    mov cx, ax
    add cx, 3
    push cx
    push dx
    call GetTile
    call IsSolidTile
    jc .mush_landed

    mov cx, ax
    add cx, 12
    push cx
    push dx
    call GetTile
    call IsSolidTile
    jnc .mush_check_mario

.mush_landed:
    ; Snap mushroom to top of solid tile
    and dx, 0FFF0h
    sub dx, 16
    shl dx, 4
    mov [mush_world_y], dx
    mov word [mush_vy], 0
    jmp .mush_check_mario

.mush_done_near:
    jmp .mush_done

.mush_check_mario:
 ; 3. Rectangle-overlap test with Mario
    mov ax, [mush_world_x]
    sar ax, 4                       ; AX = mush_x
    mov bx, [mush_world_y]
    sar bx, 4                       ; BX = mush_y

    mov cx, [mario_world_x]
    sar cx, 4                       ; CX = mario_x
    mov dx, [mario_world_y]
    sar dx, 4                       ; DX = mario_y

    ; Horizontal overlap: mario_x < mush_x + 16 && mario_x + 16 > mush_x
    push ax
    add ax, 16
    cmp cx, ax
    pop ax
    jge .mush_done_near
    push cx
    add cx, 16
    cmp cx, ax
    pop cx
    jle .mush_done_near

    ; Vertical overlap: mario_y < mush_y + 16 && mario_y + mario_h > mush_y
    push bx
    add bx, 16
    cmp dx, bx
    pop bx
    jge .mush_done_near

    mov ax, 16
    cmp byte [mario_form], 1
    jne .mush_vcheck
    mov ax, 32
.mush_vcheck:
    add dx, ax
    cmp dx, bx
    jle .mush_done_near
    ; Overlap confirmed! Collect Mushroom (+1000 points)
    mov byte [mush_active], 0
    push SCORE_MUSHROOM
    call AddScore

    ; Transform Small Mario (HP=1) -> Super Mario (HP=2), keeping feet fixed
    cmp byte [mario_form], 0
    jne .mush_done
    mov byte [mario_form], 1
    mov byte [mario_hp], HP_SUPER
    sub word [mario_world_y], 0100h ; Shift y_top up by 16 pixels (16 << 4) so feet stay fixed
    jmp .mush_done

.mush_despawn:
    mov byte [mush_active], 0

.mush_done:
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; Procedure: DrawMushroom
; Purpose:   Draws the active Mushroom sprite if visible within screen bounds.
; Inputs:    Reads [mush_active], [mush_world_x], [mush_world_y]
; Outputs:   Calls DrawSprite into [render_target_seg]
; Registers: Preserves ALL
DrawMushroom:
    push ax
    push bx

    cmp byte [mush_active], 1
    jne .drawmush_done

    mov ax, [mush_world_x]
    sar ax, 4
    push ax
    call WorldToScreenX             ; AX = signed screen_x, CF=1 if culled
    jc .drawmush_done

    push ax                         ; Param 1: screen_x
    mov bx, [mush_world_y]
    sar bx, 4
    push bx                         ; Param 2: screen_y
    push spr_mushroom               ; Param 3: bitmap address
    push 0                          ; Param 4: flags (16x16, normal)
    call DrawSprite

.drawmush_done:
    pop bx
    pop ax
    ret

; Helper Procedure: IsSolidTile
; Purpose:   Sets CF=1 if tile code in AL is solid (01h..0Ah), CF=0 otherwise.
; Inputs:    AL = tile code
; Outputs:   CF = 1 (solid) or 0 (non-solid)
; Registers: Preserves ALL except FLAGS
IsSolidTile:
    cmp al, TILE_GROUND
    jb .not_solid
    cmp al, TILE_STAIR
    ja .not_solid
    stc
    ret
.not_solid:
    clc
    ret

; ==============================================================================
; SECTION D: HEADS-UP DISPLAY (HUD) RENDERING (MODULE 13)
; ==============================================================================

; Procedure: DrawGlyph8x8
; Purpose:   Renders an 8x8 monochrome bitmap glyph at (x, y) in the given color.
; Inputs:    Stack parameters:
;              [bp+10] = x
;              [bp+8]  = y
;              [bp+6]  = glyph bitmap offset (8 bytes)
;              [bp+4]  = color
; Outputs:   Draws glyph pixels into [render_target_seg]
; Registers: Preserves ALL (cleans 8 bytes from stack)
DrawGlyph8x8:
    push bp
    mov bp, sp
    push ax
    push bx
    push cx
    push dx
    push si
    push di

    mov si, [bp+6]                  ; SI = glyph bitmap address
    mov dx, [bp+8]                  ; DX = current screen Y
    xor di, di                      ; DI = row counter (0..7)

.glyph_row:
    lodsb
    mov ah, 80h                     ; Bitmask starting at leftmost pixel (bit 7)
    mov bx, [bp+10]                 ; BX = current screen X

.glyph_col:
    test al, ah
    jz .glyph_next_bit

    push bx                         ; x
    push dx                         ; y
    push word [bp+4]                ; color
    call PutPixel

.glyph_next_bit:
    inc bx
    shr ah, 1
    jnz .glyph_col

    inc dx
    inc di
    cmp di, 8
    jb .glyph_row

    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    pop bp
    ret 8

; Procedure: DrawDecimalPadded
; Purpose:   Converts a 32-bit unsigned integer (DX:AX) into decimal digits via
;            repeated division by 10, pushing remainders onto the stack and
;            popping them in reverse order with leading-zero padding.
; Inputs:    Stack parameters:
;              [bp+12] = x (starting screen X)
;              [bp+10] = y (screen Y)
;              [bp+8]  = num_digits (e.g., 6 for Score, 3 for Time, 2 for Coins)
;              [bp+6]  = value_high (upper 16 bits)
;              [bp+4]  = value_low (lower 16 bits)
; Outputs:   Renders zero-padded decimal digits in white (COLOR_HUD_TEXT)
; Registers: Preserves ALL (cleans 10 bytes from stack)
DrawDecimalPadded:
    push bp
    mov bp, sp
    push ax
    push bx
    push cx
    push dx
    push si
    push di

    mov ax, [bp+4]                  ; AX = low word
    mov dx, [bp+6]                  ; DX = high word
    mov cx, [bp+8]                  ; CX = digit count
    mov bx, 10                      ; Divisor = 10
    xor di, di                      ; DI = pushed digit counter

.div_loop:
    ; 32-bit unsigned division (DX:AX) / 10 -> quotient in DX:AX, remainder in SI
    push ax                         ; Save low word
    mov ax, dx
    xor dx, dx
    div bx                          ; AX = high_quot, DX = high_rem
    mov si, ax                      ; SI = high_quot
    pop ax                          ; Restore low word (DX still holds high_rem!)
    div bx                          ; AX = low_quot, DX = final remainder (0..9)
    push dx                         ; Push remainder digit onto stack
    mov dx, si                      ; DX:AX = full 32-bit quotient
    inc di
    cmp di, cx
    jb .div_loop

    ; Pop digits in reverse order and draw left-to-right
    mov bx, [bp+12]                 ; BX = current X

.pop_draw_loop:
    pop ax                          ; AX = digit (0..9)
    shl ax, 3                       ; Offset = digit * 8 bytes
    add ax, hud_font_digits

    push bx                         ; x
    push word [bp+10]               ; y
    push ax                         ; glyph address
    push COLOR_HUD_TEXT             ; white
    call DrawGlyph8x8

    add bx, 8                       ; Advance 8 pixels per character
    dec di
    jnz .pop_draw_loop

    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    pop bp
    ret 10

; Procedure: DrawHUDHeart
; Purpose:   Draws an 8x8 heart icon at (x, y) in red (filled) or dark gray (empty).
; Inputs:    Stack parameters:
;              [bp+8] = x
;              [bp+6] = y
;              [bp+4] = color (COLOR_HEART or COLOR_HEART_EMPTY)
; Outputs:   Draws heart icon into [render_target_seg]
; Registers: Preserves ALL (cleans 6 bytes from stack)
DrawHUDHeart:
    push bp
    mov bp, sp
    push ax
    push bx

    mov ax, [bp+8]                  ; x
    mov bx, [bp+6]                  ; y

    ; Top two lobes: (x+1, y, 2x2) and (x+4, y, 2x2)
    inc ax
    push ax
    push bx
    push 2
    push 2
    push word [bp+4]
    call FillRect

    add ax, 3
    push ax
    push bx
    push 2
    push 2
    push word [bp+4]
    call FillRect

    ; Middle wide body: (x, y+2, 7x2)
    mov ax, [bp+8]
    add bx, 2
    push ax
    push bx
    push 7
    push 2
    push word [bp+4]
    call FillRect

    ; Lower taper: (x+1, y+4, 5x1), (x+2, y+5, 3x1), (x+3, y+6, 1x1)
    inc ax
    add bx, 2
    push ax
    push bx
    push 5
    push 1
    push word [bp+4]
    call FillRect

    inc ax
    inc bx
    push ax
    push bx
    push 3
    push 1
    push word [bp+4]
    call FillRect

    inc ax
    inc bx
    push ax
    push bx
    push 1
    push 1
    push word [bp+4]
    call FillRect

    pop bx
    pop ax
    pop bp
    ret 6

; Procedure: DrawHUD
; Purpose:   Renders the complete top 16-pixel HUD strip (row 0, y=0..15):
;            SCORE (6 digits), COINS (x00), WORLD (1-1), TIME (3 digits),
;            LIVES (x3), and HEALTH (2 heart icons) per Section 5.14.
; Inputs:    Reads [score_high], [score_low], [coins], [level_time], [lives], [mario_hp]
; Outputs:   Draws HUD bar into [render_target_seg]
; Registers: Preserves ALL
DrawHUD:
    push ax

    ; 1. Clear top 16-pixel HUD strip to solid black
    push 0
    push 0
    push SCREEN_WIDTH
    push HUD_HEIGHT
    push COLOR_BLACK
    call FillRect

    ; --------------------------------------------------------------------------
    ; Column 1 (x = 8): "SCORE" + 6-digit zero-padded score
    ; --------------------------------------------------------------------------
    push 8
    push 0
    push hud_font_letters + (0 * 8) ; 'S'
    push COLOR_HUD_GOLD
    call DrawGlyph8x8
    push 16
    push 0
    push hud_font_letters + (1 * 8) ; 'C'
    push COLOR_HUD_GOLD
    call DrawGlyph8x8
    push 24
    push 0
    push hud_font_letters + (2 * 8) ; 'O'
    push COLOR_HUD_GOLD
    call DrawGlyph8x8
    push 32
    push 0
    push hud_font_letters + (3 * 8) ; 'R'
    push COLOR_HUD_GOLD
    call DrawGlyph8x8
    push 40
    push 0
    push hud_font_letters + (4 * 8) ; 'E'
    push COLOR_HUD_GOLD
    call DrawGlyph8x8

    push 8                          ; x = 8
    push 8                          ; y = 8
    push 6                          ; 6 digits
    push word [score_high]
    push word [score_low]
    call DrawDecimalPadded

    ; --------------------------------------------------------------------------
    ; Column 2 (x = 72): "COINS" + "x" + 2-digit coin count
    ; --------------------------------------------------------------------------
    push 72
    push 0
    push hud_font_letters + (1 * 8) ; 'C'
    push COLOR_HUD_GOLD
    call DrawGlyph8x8
    push 80
    push 0
    push hud_font_letters + (2 * 8) ; 'O'
    push COLOR_HUD_GOLD
    call DrawGlyph8x8
    push 88
    push 0
    push hud_font_letters + (5 * 8) ; 'I'
    push COLOR_HUD_GOLD
    call DrawGlyph8x8
    push 96
    push 0
    push hud_font_letters + (6 * 8) ; 'N'
    push COLOR_HUD_GOLD
    call DrawGlyph8x8
    push 104
    push 0
    push hud_font_letters + (0 * 8) ; 'S'
    push COLOR_HUD_GOLD
    call DrawGlyph8x8

    push 76
    push 8
    push hud_font_letters + (15 * 8); 'X'
    push COLOR_COIN
    call DrawGlyph8x8

    xor ah, ah
    mov al, [coins]
    push 84                         ; x = 84
    push 8                          ; y = 8
    push 2                          ; 2 digits
    push 0                          ; high = 0
    push ax                         ; low = coins
    call DrawDecimalPadded

    ; --------------------------------------------------------------------------
    ; Column 3 (x = 128): "WORLD" + "1-1"
    ; --------------------------------------------------------------------------
    push 128
    push 0
    push hud_font_letters + (7 * 8) ; 'W'
    push COLOR_HUD_GOLD
    call DrawGlyph8x8
    push 136
    push 0
    push hud_font_letters + (2 * 8) ; 'O'
    push COLOR_HUD_GOLD
    call DrawGlyph8x8
    push 144
    push 0
    push hud_font_letters + (3 * 8) ; 'R'
    push COLOR_HUD_GOLD
    call DrawGlyph8x8
    push 152
    push 0
    push hud_font_letters + (8 * 8) ; 'L'
    push COLOR_HUD_GOLD
    call DrawGlyph8x8
    push 160
    push 0
    push hud_font_letters + (9 * 8) ; 'D'
    push COLOR_HUD_GOLD
    call DrawGlyph8x8

    push 136
    push 8
    push hud_font_digits + (1 * 8)  ; '1'
    push COLOR_HUD_TEXT
    call DrawGlyph8x8
    push 144
    push 8
    push hud_font_letters + (16 * 8); '-'
    push COLOR_HUD_TEXT
    call DrawGlyph8x8
    push 152
    push 8
    push hud_font_digits + (1 * 8)  ; '1'
    push COLOR_HUD_TEXT
    call DrawGlyph8x8

    ; --------------------------------------------------------------------------
    ; Column 4 (x = 184): "TIME" + 3-digit countdown timer
    ; --------------------------------------------------------------------------
    push 184
    push 0
    push hud_font_letters + (10 * 8); 'T'
    push COLOR_HUD_GOLD
    call DrawGlyph8x8
    push 192
    push 0
    push hud_font_letters + (5 * 8) ; 'I'
    push COLOR_HUD_GOLD
    call DrawGlyph8x8
    push 200
    push 0
    push hud_font_letters + (11 * 8); 'M'
    push COLOR_HUD_GOLD
    call DrawGlyph8x8
    push 208
    push 0
    push hud_font_letters + (4 * 8) ; 'E'
    push COLOR_HUD_GOLD
    call DrawGlyph8x8

    push 188                        ; x = 188
    push 8                          ; y = 8
    push 3                          ; 3 digits
    push 0                          ; high = 0
    push word [level_time]          ; low = level_time (0..300)
    call DrawDecimalPadded

    ; --------------------------------------------------------------------------
    ; Column 5 (x = 228): "LIVES" + "x" + 1-digit lives
    ; --------------------------------------------------------------------------
    push 228
    push 0
    push hud_font_letters + (8 * 8) ; 'L'
    push COLOR_HUD_GOLD
    call DrawGlyph8x8
    push 236
    push 0
    push hud_font_letters + (5 * 8) ; 'I'
    push COLOR_HUD_GOLD
    call DrawGlyph8x8
    push 244
    push 0
    push hud_font_letters + (12 * 8); 'V'
    push COLOR_HUD_GOLD
    call DrawGlyph8x8
    push 252
    push 0
    push hud_font_letters + (4 * 8) ; 'E'
    push COLOR_HUD_GOLD
    call DrawGlyph8x8
    push 260
    push 0
    push hud_font_letters + (0 * 8) ; 'S'
    push COLOR_HUD_GOLD
    call DrawGlyph8x8

    push 236
    push 8
    push hud_font_letters + (15 * 8); 'X'
    push COLOR_HUD_TEXT
    call DrawGlyph8x8

    xor ah, ah
    mov al, [lives]
    push 244                        ; x = 244
    push 8                          ; y = 8
    push 2                          ; 2 digits
    push 0
    push ax
    call DrawDecimalPadded

    ; --------------------------------------------------------------------------
    ; Column 6 (x = 276): "HP" + Two Heart Icons (Red = Filled, Gray = Empty)
    ; --------------------------------------------------------------------------
    push 284
    push 0
    push hud_font_letters + (13 * 8); 'H'
    push COLOR_HUD_GOLD
    call DrawGlyph8x8
    push 292
    push 0
    push ui_font_extra + (1 * 8)    ; 'P'
    push COLOR_HUD_GOLD
    call DrawGlyph8x8

    ; Heart 1 (filled red if mario_hp >= 1)
    mov ax, COLOR_HEART_EMPTY
    cmp byte [mario_hp], 1
    jb .draw_h1
    mov ax, COLOR_HEART
.draw_h1:
    push 282
    push 8
    push ax
    call DrawHUDHeart

    ; Heart 2 (filled red if mario_hp >= 2)
    mov ax, COLOR_HEART_EMPTY
    cmp byte [mario_hp], 2
    jb .draw_h2
    mov ax, COLOR_HEART
.draw_h2:
    push 294
    push 8
    push ax
    call DrawHUDHeart

    pop ax
    ret

; ==============================================================================
; MODULE 14 (PART A): MENUS, OVERLAYS & SCREEN LAYOUTS
; Author: Talia (Phase 5 - Step 1)
; ==============================================================================

; UI Color Constants
COLOR_UI_DARK_BG    equ 01h         ; Deep navy/blue background for Level Complete
COLOR_UI_GOLD       equ 2Ch         ; Gold/yellow highlight & borders
COLOR_UI_RED        equ 28h         ; Mario red for Title & Game Over
COLOR_UI_GREEN      equ 0Ah         ; Bright green for prompt text

; Title Screen Menu Selection State (0 = START GAME, 1 = EXIT)
title_menu_selection db 0

; ------------------------------------------------------------------------------
; Extended 8x8 Bitmap Font Glyphs (Letters & Symbols not in hud_font_letters)
; ------------------------------------------------------------------------------
ui_font_extra:
    db 66h,66h,66h,66h,66h,66h,3Ch,00h ; 0: 'U'
    db 7Ch,66h,66h,7Ch,60h,60h,60h,00h ; 1: 'P'
    db 3Ch,66h,60h,6Eh,66h,66h,3Eh,00h ; 2: 'G'
    db 7Ch,66h,66h,7Ch,66h,66h,7Ch,00h ; 3: 'B'
    db 7Eh,60h,60h,7Ch,60h,60h,60h,00h ; 4: 'F'
    db 66h,66h,3Ch,18h,18h,18h,18h,00h ; 5: 'Y'
    db 66h,6Ch,78h,70h,78h,6Ch,66h,00h ; 6: 'K'
    db 18h,18h,18h,18h,18h,00h,18h,00h ; 7: '!'
    db 00h,18h,18h,00h,18h,18h,00h,00h ; 8: ':'
    db 00h,18h,18h,7Eh,18h,18h,00h,00h ; 9: '+'
    db 00h,00h,7Eh,00h,7Eh,00h,00h,00h ; 10: '='
    db 30h,18h,0Ch,06h,0Ch,18h,30h,00h ; 11: '>'
    db 18h,18h,18h,18h,18h,18h,18h,00h ; 12: '|'

; Null-Terminated UI Text Strings
str_title_super     db 'SUPER MARIO', 0
str_title_engine    db 'ENGINE', 0
str_menu_start      db 'START GAME', 0
str_menu_exit       db 'EXIT', 0
str_menu_cursor     db '>', 0
str_team_credits    db 'AMNA | TALIA | RAYYAN', 0

str_paused_hdr      db 'PAUSED', 0
str_paused_sub      db 'PRESS P TO RESUME', 0

str_world_1_1       db 'WORLD 1-1', 0
str_lives_left      db 'LIVES LEFT', 0
str_x_mult          db 'X', 0

str_lvl_complete    db 'LEVEL COMPLETE!', 0
str_lbl_score       db 'SCORE', 0
str_lbl_coins       db 'COINS', 0
str_lbl_time_left   db 'TIME LEFT', 0
str_lbl_time_bonus  db 'TIME BONUS', 0
str_lbl_final_score db 'FINAL SCORE', 0
str_press_enter_cnt db 'PRESS ENTER TO CONTINUE', 0

str_game_over       db 'GAME OVER', 0
str_go_score        db 'FINAL SCORE:', 0
str_go_coins        db 'COINS:', 0
str_go_time         db 'TIME:', 0
str_press_enter_ttl db 'PRESS ENTER FOR TITLE', 0

; ==============================================================================
; HELPER: DrawString8x8
; Purpose:   Renders a null-terminated uppercase ASCII string at (x, y) using
;            the 8x8 bitmap font tables (hud_font_digits, hud_font_letters,
;            and ui_font_extra).
; Inputs:    Stack parameters:
;              [bp+10] = x (starting screen X)
;              [bp+8]  = y (screen Y)
;              [bp+6]  = string offset (null-terminated)
;              [bp+4]  = color (0..255)
; Outputs:   Draws characters left-to-right (8px advance per char)
; Registers: Preserves ALL (cleans 8 bytes from stack)
; ==============================================================================
DrawString8x8:
    push bp
    mov bp, sp
    push ax
    push bx
    push cx
    push si

    mov bx, [bp+10]                 ; BX = current screen X
    mov si, [bp+6]                  ; SI = pointer to string

.str_loop:
    xor ah, ah
    mov al, [si]                    ; AL = next ASCII character
    cmp al, 0                       ; Null terminator?
    jne .str_not_done
    jmp .str_done
.str_not_done:

    cmp al, ' '                     ; Space character -> just advance X by 8
    jne .str_not_space
    jmp .str_advance
.str_not_space:

    ; Check digits '0'..'9'
    cmp al, '0'
    jae .check_digit_upper
    jmp .check_symbols
.check_digit_upper:
    cmp al, '9'
    ja .check_letters
    sub al, '0'
    shl ax, 3
    add ax, hud_font_digits
    jmp .draw_char

.check_letters:
    ; Lookup letter in hud_font_letters or ui_font_extra
    mov cx, hud_font_letters + (14 * 8) ; 'A'
    cmp al, 'A'
    je .use_cx_mid
    mov cx, ui_font_extra + (3 * 8)     ; 'B'
    cmp al, 'B'
    je .use_cx_mid
    mov cx, hud_font_letters + (1 * 8)  ; 'C'
    cmp al, 'C'
    je .use_cx_mid
    mov cx, hud_font_letters + (9 * 8)  ; 'D'
    cmp al, 'D'
    je .use_cx_mid
    mov cx, hud_font_letters + (4 * 8)  ; 'E'
    cmp al, 'E'
    je .use_cx_mid
    mov cx, ui_font_extra + (4 * 8)     ; 'F'
    cmp al, 'F'
    je .use_cx_mid
    mov cx, ui_font_extra + (2 * 8)     ; 'G'
    cmp al, 'G'
    je .use_cx_mid
 mov cx, hud_font_letters + (13 * 8) ; 'H'
    cmp al, 'H'
    je .use_cx_mid
    jmp .check_letters_part2

.use_cx_mid:
    jmp .use_cx

.check_letters_part2:
    mov cx, hud_font_letters + (5 * 8)  ; 'I'
    cmp al, 'I'
    je .use_cx_mid
    mov cx, ui_font_extra + (6 * 8)     ; 'K'
    cmp al, 'K'
    je .use_cx_mid
    mov cx, hud_font_letters + (8 * 8)  ; 'L'
    cmp al, 'L'
    je .use_cx_mid
    mov cx, hud_font_letters + (11 * 8) ; 'M'
    cmp al, 'M'
    je .use_cx_mid
    mov cx, hud_font_letters + (6 * 8)  ; 'N'
    cmp al, 'N'
    je .use_cx_mid
    mov cx, hud_font_letters + (2 * 8)  ; 'O'
    cmp al, 'O'
    je .use_cx_mid
    mov cx, ui_font_extra + (1 * 8)     ; 'P'
    cmp al, 'P'
    je .use_cx_mid
    mov cx, hud_font_letters + (3 * 8)  ; 'R'
    cmp al, 'R'
    je .use_cx_mid
    mov cx, hud_font_letters + (0 * 8)  ; 'S'
    cmp al, 'S'
    je .use_cx_mid
    mov cx, hud_font_letters + (10 * 8) ; 'T'
    cmp al, 'T'
    je .use_cx_mid
    mov cx, ui_font_extra + (0 * 8)     ; 'U'
    cmp al, 'U'
    je .use_cx_mid
    mov cx, hud_font_letters + (12 * 8) ; 'V'
    cmp al, 'V'
    je .use_cx_mid
    mov cx, hud_font_letters + (7 * 8)  ; 'W'
    cmp al, 'W'
    je .use_cx_mid
    mov cx, hud_font_letters + (15 * 8) ; 'X'
    cmp al, 'X'
    je .use_cx_mid
    mov cx, ui_font_extra + (5 * 8)     ; 'Y'
    cmp al, 'Y'
    je .use_cx_mid
    jmp .str_advance
.check_symbols:
    mov cx, hud_font_letters + (16 * 8) ; '-'
    cmp al, '-'
    je .use_cx
    mov cx, ui_font_extra + (7 * 8)     ; '!'
    cmp al, '!'
    je .use_cx
    mov cx, ui_font_extra + (8 * 8)     ; ':'
    cmp al, ':'
    je .use_cx
    mov cx, ui_font_extra + (9 * 8)     ; '+'
    cmp al, '+'
    je .use_cx
    mov cx, ui_font_extra + (10 * 8)    ; '='
    cmp al, '='
    je .use_cx
    mov cx, ui_font_extra + (11 * 8)    ; '>'
    cmp al, '>'
    je .use_cx
    mov cx, ui_font_extra + (12 * 8)    ; '|'
    cmp al, '|'
    je .use_cx
    jmp .str_advance

.use_cx:
    mov ax, cx

.draw_char:
    push bx                         ; x
    push word [bp+8]                ; y
    push ax                         ; glyph address
    push word [bp+4]                ; color
    call DrawGlyph8x8

.str_advance:
    add bx, 8
    inc si
    jmp .str_loop

.str_done:
    pop si
    pop cx
    pop bx
    pop ax
    pop bp
    ret 8

; ==============================================================================
; 1. TITLE SCREEN (Section 5.12 & Figure 1)
; Procedure: DrawTitleScreen
; Purpose:   Renders the main Title Screen with brick border, ground strip,
;            "SUPER MARIO ENGINE" title, interactive START GAME / EXIT menu box,
;            Mario & Goomba sprites, and team credits.
; Inputs:    Reads [title_menu_selection] (0 = START GAME, 1 = EXIT)
; Outputs:   Renders Title Screen and flips buffer to VGA memory
; Registers: Preserves ALL
; ==============================================================================
DrawTitleScreen:
    push ax
    push cx

    ; 1. Fill background with sky blue
    push COLOR_SKY
    call ClearFrameBuffer

    ; 2. Draw top and bottom brick borders (cols 0..19)
    xor cx, cx
.title_horiz_bricks:
    mov ax, cx
    shl ax, 4                       ; x = col * 16

    push ax
    push 0                          ; Top row (y = 0)
    push TILE_BRICK
    call DrawTile

    push ax
    push 176                        ; Bottom border row (y = 176)
    push TILE_BRICK
    call DrawTile

    inc cx
    cmp cx, GRID_COLS
    jb .title_horiz_bricks

    ; 3. Draw left (x=0) and right (x=304) vertical brick pillars + ground strip (y=160)
    mov cx, 1                       ; rows 1..10
.title_vert_bricks:
    mov ax, cx
    shl ax, 4                       ; y = row * 16

    push 0
    push ax
    push TILE_BRICK
    call DrawTile

    push 304
    push ax
    push TILE_BRICK
    call DrawTile

    inc cx
    cmp cx, 11
    jb .title_vert_bricks

    ; Ground floor inside frame (cols 1..18 at y=160)
    mov cx, 1
.title_ground_loop:
    mov ax, cx
    shl ax, 4
    push ax
    push 160
    push TILE_GROUND
    call DrawTile
    inc cx
    cmp cx, 19
    jb .title_ground_loop

    ; 4. Draw Game Title Banner ("SUPER MARIO" with drop shadow + "ENGINE")
    push 117
    push 33
    push str_title_super
    push COLOR_BLACK                ; Drop shadow
    call DrawString8x8

    push 116
    push 32
    push str_title_super
    push COLOR_UI_RED               ; Red title text
    call DrawString8x8

    push 136
    push 48
    push str_title_engine
    push COLOR_HUD_TEXT             ; White subtitle
    call DrawString8x8

    ; 5. Draw Menu Box (x=96, y=76, w=128, h=56) with white border
    push 96
    push 76
    push 128
    push 56
    push COLOR_HUD_TEXT
    call FillRect

    push 98
    push 78
    push 124
    push 52
    push COLOR_BLACK
    call FillRect

    ; Draw START GAME option (highlighted gold if title_menu_selection == 0)
    mov ax, COLOR_HUD_TEXT
    cmp byte [title_menu_selection], 0
    jne .draw_start_opt
    push 108
    push 88
    push str_menu_cursor            ; '>' cursor
    push COLOR_UI_GOLD
    call DrawString8x8
    mov ax, COLOR_UI_GOLD
.draw_start_opt:
    push 124
    push 88
    push str_menu_start
    push ax
    call DrawString8x8

    ; Draw EXIT option (highlighted gold if title_menu_selection == 1)
    mov ax, COLOR_HUD_TEXT
    cmp byte [title_menu_selection], 1
    jne .draw_exit_opt
    push 108
    push 108
    push str_menu_cursor            ; '>' cursor
    push COLOR_UI_GOLD
    call DrawString8x8
    mov ax, COLOR_UI_GOLD
.draw_exit_opt:
    push 124
    push 108
    push str_menu_exit
    push ax
    call DrawString8x8

    ; 6. Draw decorative Mario & Goomba sprites standing on ground (y = 144)
    push 36
    push 144
    push spr_mario_small_stand
    push 0
    call DrawSprite

    push 268
    push 144
    push spr_goomba_walk
    push 0
    call DrawSprite

    ; 7. Draw Team Credits centered on bottom brick bar (y = 180)
    push 76
    push 180
    push str_team_credits
    push COLOR_HUD_TEXT
    call DrawString8x8

    call FlipFrameBuffer
    pop cx
    pop ax
    ret

; ==============================================================================
; 2. PAUSE OVERLAY (Section 5.12 & Figure 12)
; Procedure: DrawPauseOverlay
; Purpose:   Draws a centered "PAUSED" dialog box directly over the current
;            gameplay screen without erasing the background picture.
; Inputs:    None
; Outputs:   Draws overlay box into buffer and flips to VGA memory
; Registers: Preserves ALL
; ==============================================================================
DrawPauseOverlay:
    ; Outer white frame (x=84, y=72, w=152, h=52)
    push 84
    push 72
    push 152
    push 52
    push COLOR_HUD_TEXT
    call FillRect

    ; Inner solid black box (x=86, y=74, w=148, h=48)
    push 86
    push 74
    push 148
    push 48
    push COLOR_BLACK
    call FillRect

    ; "PAUSED" in gold (centered at x=136, y=84)
    push 136
    push 84
    push str_paused_hdr
    push COLOR_UI_GOLD
    call DrawString8x8

    ; "PRESS P TO RESUME" in white (centered at x=92, y=104)
    push 92
    push 104
    push str_paused_sub
    push COLOR_HUD_TEXT
    call DrawString8x8

    call FlipFrameBuffer
    ret

; ==============================================================================
; 3. LIFE-LOST SCREEN (Section 5.8 & Figure 7b)
; Procedure: DrawLifeLostScreen
; Purpose:   Displays black screen with "WORLD 1-1", Small Mario sprite,
;            remaining lives count, and "LIVES LEFT" for ~2 seconds after death.
; Inputs:    Reads [lives]
; Outputs:   Renders Life-Lost screen and flips buffer to VGA memory
; Registers: Preserves ALL
; ==============================================================================
DrawLifeLostScreen:
    push ax

    push COLOR_BLACK
    call ClearFrameBuffer

    ; "WORLD 1-1" centered at x=124, y=48
    push 124
    push 48
    push str_world_1_1
    push COLOR_HUD_TEXT
    call DrawString8x8

    ; Small Mario sprite at x=116, y=88
    push 116
    push 88
    push spr_mario_small_stand
    push 0
    call DrawSprite

    ; "X" at x=148, y=92
    push 148
    push 92
    push str_x_mult
    push COLOR_HUD_TEXT
    call DrawString8x8

    ; Remaining lives count (2 digits) at x=168, y=92
    xor ah, ah
    mov al, [lives]
    push 168
    push 92
    push 2
    push 0
    push ax
    call DrawDecimalPadded

    ; "LIVES LEFT" in gold centered at x=120, y=132
    push 120
    push 132
    push str_lives_left
    push COLOR_UI_GOLD
    call DrawString8x8

    call FlipFrameBuffer
    pop ax
    ret

; ==============================================================================
; 4. LEVEL COMPLETE SCREEN (Section 5.11 & Figure 10)
; Procedure: DrawLevelCompleteScreen
; Purpose:   Displays the Level Complete recap screen with a gold border,
;            current score, coins, time left x 50 bonus, and final score.
;            (Note: Caller/WinSequence adds time_bonus to score before or here.)
; Inputs:    Reads [score_high], [score_low], [coins], [level_time]
; Outputs:   Renders Level Complete screen and flips buffer to VGA memory
; Registers: Preserves ALL
; ==============================================================================
DrawLevelCompleteScreen:
    push ax
    push bx
    push dx

    push COLOR_UI_DARK_BG
    call ClearFrameBuffer

    ; Outer gold border frame (x=16, y=14, w=288, h=172)
    push 16
    push 14
    push 288
    push 172
    push COLOR_UI_GOLD
    call FillRect

    ; Inner dark background (x=19, y=17, w=282, h=166)
    push 19
    push 17
    push 282
    push 166
    push COLOR_UI_DARK_BG
    call FillRect

    ; Header: "LEVEL COMPLETE!" in gold (x=100, y=30)
    push 100
    push 30
    push str_lvl_complete
    push COLOR_UI_GOLD
    call DrawString8x8

    ; Row 1: "SCORE" + 6-digit score
    push 56
    push 56
    push str_lbl_score
    push COLOR_HUD_TEXT
    call DrawString8x8

    push 164
    push 56
    push 6
    push word [score_high]
    push word [score_low]
    call DrawDecimalPadded

    ; Row 2: "COINS" + "X" + 2-digit coins
    push 56
    push 74
    push str_lbl_coins
    push COLOR_HUD_TEXT
    call DrawString8x8

    push 164
    push 74
    push str_x_mult
    push COLOR_HUD_TEXT
    call DrawString8x8

    xor ah, ah
    mov al, [coins]
    push 180
    push 74
    push 2
    push 0
    push ax
    call DrawDecimalPadded

    ; Row 3: "TIME LEFT" + 3-digit saved time before tally drain
    push 56
    push 92
    push str_lbl_time_left
    push COLOR_HUD_TEXT
    call DrawString8x8

    push 164
    push 92
    push 3
    push 0
    push word [level_clear_time_saved]
    call DrawDecimalPadded

    ; Read accumulated Time Bonus (level_clear_time_saved * 50, fits in 16-bit AX)
    mov bx, [level_clear_bonus]

    ; Row 4: "TIME BONUS" + "+" + 5-digit bonus
    push 56
    push 110
    push str_lbl_time_bonus
    push COLOR_HUD_TEXT
    call DrawString8x8

    push 164
    push 110
    push ui_font_extra + (9 * 8)    ; '+' glyph
    push COLOR_HUD_TEXT
    call DrawGlyph8x8

    push 180
    push 110
    push 5
    push 0
    push bx
    call DrawDecimalPadded

    ; Row 5: "FINAL SCORE" + 6-digit score in gold
    push 56
    push 132
    push str_lbl_final_score
    push COLOR_HUD_TEXT
    call DrawString8x8

    push 164
    push 132
    push 6
    push word [score_high]
    push word [score_low]
    call DrawDecimalPadded

    ; Footer prompt: "PRESS ENTER TO CONTINUE" in green (x=68, y=162)
    push 68
    push 162
    push str_press_enter_cnt
    push COLOR_UI_GREEN
    call DrawString8x8

    call FlipFrameBuffer
    pop dx
    pop bx
    pop ax
    ret

; ==============================================================================
; 5. GAME OVER SCREEN (Section 5.12 & Figure 11)
; Procedure: DrawGameOverScreen
; Purpose:   Displays black Game Over screen with red border, final score,
;            coins, time, and prompt to return to Title screen.
; Inputs:    Reads [score_high], [score_low], [coins], [level_time]
; Outputs:   Renders Game Over screen and flips buffer to VGA memory
; Registers: Preserves ALL
; ==============================================================================
DrawGameOverScreen:
    push ax

    push COLOR_BLACK
    call ClearFrameBuffer

    ; Outer red border frame (x=28, y=24, w=264, h=152)
    push 28
    push 24
    push 264
    push 152
    push COLOR_UI_RED
    call FillRect

    ; Inner black area (x=31, y=27, w=258, h=146)
    push 31
    push 27
    push 258
    push 146
    push COLOR_BLACK
    call FillRect

    ; Header: "GAME OVER" in red (x=124, y=48)
    push 124
    push 48
    push str_game_over
    push COLOR_UI_RED
    call DrawString8x8

    ; "FINAL SCORE:" + 6-digit score (x=84, y=82)
    push 84
    push 82
    push str_go_score
    push COLOR_HUD_TEXT
    call DrawString8x8

    push 188
    push 82
    push 6
    push word [score_high]
    push word [score_low]
    call DrawDecimalPadded

    ; "COINS:" + 2-digit coins (x=68, y=106)
    push 68
    push 106
    push str_go_coins
    push COLOR_UI_GOLD
    call DrawString8x8

    xor ah, ah
    mov al, [coins]
    push 124
    push 106
    push 2
    push 0
    push ax
    call DrawDecimalPadded

   ; "TIME:" + 3-digit time (x=172, y=106)
    push 172
    push 106
    push str_go_time
    push COLOR_UI_GOLD
    call DrawString8x8

    push 220
    push 106
    push 3
    push 0
    push word [level_time]
    call DrawDecimalPadded

    ; Footer prompt: "PRESS ENTER FOR TITLE" (x=76, y=144)
    push 76
    push 144
    push str_press_enter_ttl
    push COLOR_HUD_TEXT
    call DrawString8x8

    call FlipFrameBuffer
    pop ax
    ret

; -------------------------------------------------------------------------
; ResetFullGame: Resets score, coins, lives, and form for a brand-new game
; -------------------------------------------------------------------------
ResetFullGame:
    mov word [score_low], 0
    mov word [score_high], 0
    mov byte [coins], 0
    mov byte [lives], START_LIVES
    mov byte [mario_form], 0
    mov byte [mario_hp], HP_SMALL
    ret

; -------------------------------------------------------------------------
; ResetLevelAndMario: Resets map, Mario position, camera, timer, and enemies
; -------------------------------------------------------------------------
ResetLevelAndMario:
    ; Restore original level map
    call ResetMap

    ; Reset Mario form/health and coordinates (X = 32, Y = 144)
    mov byte [mario_form], 0
    mov byte [mario_hp], HP_SMALL
    call InitMarioPhysics
    mov byte [mario_facing], 0
    mov byte [mario_invuln_timer], 0
    mov byte [mario_anim_frame], 0
    mov byte [mario_anim_timer], 0

    ; Reset Timer
    mov word [level_time], START_TIME
    mov byte [sec_tick_accum], 0
    mov byte [sec_leap_count], 0

    ; Deactivate any active mushroom
    mov byte [mush_active], 0

    ; Re-initialize Enemies
    call InitLevelEnemies
    ret