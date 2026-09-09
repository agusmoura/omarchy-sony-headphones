# Sony MDR Protocol V2 — WH-1000XM5 implementation spec

Sources (all local): `L1` = libmdr `include/mdr/ProtocolV2T1.hpp`, `L2` = `include/mdr/ProtocolV2T2.hpp`,
`LV2` = `include/mdr/ProtocolV2.hpp`, `LH` = `src/HeadphonesV2.cpp`, `LH1` = `src/HeadphonesV2T1.cpp`,
`LH2` = `src/HeadphonesV2T2.cpp`, `LP` = `include/mdr/Protocol.hpp`; `GB2` = Gadgetbridge `SonyProtocolImplV2.java`,
`GB1` = `SonyProtocolImplV1.java`, `GBM` = `Message.java`. "XM5 cap" = the captured 0x07 reply below.
All multi-byte ints are big-endian. Payload bytes below EXCLUDE the frame header.

## 0. Framing, ACK and sequence (GBM:33-51,63-72,137-200; libmdr Headphones.cpp:176-215,308-316)

```
3E | type | seq | len:u32BE | payload... | chk | 3C      chk = sum(type..payload) & 0xFF
```
Bytes 3E/3C/3D inside are escaped as `3D (b & 0xEF)`. type: `01`=ACK, `0C`=DATA_MDR (Table 1, "COMMAND_1"),
`0E`=DATA_MDR_NO2 (Table 2, "COMMAND_2"). seq is 0/1.
- Every DATA frame you RECEIVE (0C/0E) must be answered with an ACK frame (`01`, empty payload) whose seq is
  `1 - seq_received` (Headphones.cpp:186,200,308-311).
- Every DATA frame you SEND is ACKed by the device (ACK type 01, seq = your seq); libmdr waits for that ACK before
  sending the next command and then toggles its own seq (`mSeqNumber ^= 1`, Details.hpp:440-458, Headphones.cpp:179).
  GET/RET are two independent frames: `GET` -> ACK from device -> `RET` (DATA from device) -> you ACK. A SET is also
  ACK-only; the new value normally arrives as a separate NOTIFY (cmd+1 of RET) or must be re-GET (libmdr re-GETs EQ,
  LH:646,693). There is no fire-and-forget: everything is "send, await ACK". Notifies are unsolicited DATA; just ACK them.
- Command byte families (L1:375-529, L2:22-101): per feature block, `x0 GET_CAP, x1 RET_CAP, x2 GET_STATUS,
  x3 RET_STATUS, x4 SET_STATUS, x5 NTFY_STATUS, x6 GET_PARAM, x7 RET_PARAM, x8 SET_PARAM, x9 NTFY_PARAM,
  xA GET_EXT, xB RET_EXT, xC SET_EXT, xD NTFY_EXT`. Byte 1 is always the "inquired type" and MUST be echoed in SET.

## 1. Init / capability discovery

### 1.1 INIT: `00 00` -> `01 00 <ver:i32BE> <t1:EnableDisable> <t2:EnableDisable>` (L1:3475-3484, 3571-3584)
Captured `01 00 03 00 20 16 00 00` = protocolVersion 0x00302016, Table1 supported (00=ENABLE), Table2 supported.
EnableDisable: `00`=ENABLE, `01`=DISABLE (LV2:14-19). libmdr also does `02 00` -> `03 00 <capabilityCounter:u8>
<len><uniqueId>` (L1:3453-3507); optional.

### 1.2 Support functions: `06 00` -> `07 00 <count:u8> {functionType:u8, priority:u8}*count` (L1:3486-3596; LV2:246-250)
The second byte (0x21 in the capture) is NOT a "device info" id: it is the element count (33). Each pair =
(t1::FunctionType, priority) where priority 0xFF = "no UI order". libmdr only stores the set of ids (LH1:8-17).
Decoded XM5 capability list (LV2:104-244):

| id | name | id | name |
|---|---|---|---|
| 10 | CONCIERGE_DATA | 12 | CODEC_INDICATOR (codec via COMMON 0x12/0x02) |
| 13 | UPSCALING_INDICATOR (DSEE effect status) | 14 | BLE_SETUP |
| 23 | POWER_OFF | 25 (prio 21) | AUTO_POWER_OFF_WITH_WEARING_DETECTION |
| 20 | BATTERY_LEVEL_INDICATOR (single) | 27 | TANDEM_KEEP_ALIVE |
| d1 (19) | GENERAL_SETTING_1 (GB: "wide area tap"/"connect 2 devices") | 32 (26) | FW_UPDATE_MTK_TRANSFER_WITHOUT_DISCONNECTION |
| 50 (0a) | PRESET_EQ (customizable, 6-band) | 6b (06) | MODE_NC_ASM_NOISE_CANCELLING_DUAL_AMBIENT_SOUND_MODE_LEVEL_ADJUSTMENT (NC/ASM type 0x17) |
| 70 (01) | AUTO_NCASM (Adaptive Sound Control) | 90 | FIXED_MESSAGE (ALERT block) |
| a1 (0b) | PLAYBACK_CONTROLLER_WITH_CALL_VOLUME_ADJUSTMENT | c1 | ACTION_LOG_NOTIFIER |
| c2 | TIME_SERIES_OPERATIONLOG_NOTIFIER | e1 (0d) | CONNECTION_MODE_SOUND_QUALITY_CONNECTION_QUALITY (no LDAC-status variant) |
| e2 (0f) | UPSCALING_AUTO_OFF (DSEE Extreme on/auto) | f4 (14) | VOICE_ASSISTANT_SETTINGS |
| 93 | VOICE_ASSISTANT_ALERT_NOTIFICATION | 69 (1a) | AMBIENT_SOUND_CONTROL_MODE_SELECT (NC/AMB button cycle) |
| d2 (12) | GENERAL_SETTING_2 (GB: "touch sensor control panel") | f9 (27) | RESET_SETTINGS |
| b0 (28) | SAR (360 Reality Audio) | b2 (2b) | GATT_CONNECTABLE (GB "service link") |
| b6 (2a) | SAR_OPTIMIZATION_ACCEL_TYPE | f1 (23) | PLAYBACK_CONTROL_BY_WEARING_REMOVING_HEADPHONE_ON_OFF (pause when removed) |
| fd (1b) | QUICK_ACCESS | fc (09) | SMART_TALKING_MODE_TYPE2 (Speak-to-Chat) |
| b8 | INTEGRATED_AUTO_PLAY | b7 | HEAD_TRACKER_ACCEL_TYPE |
| 19 | PHONE_AND_CONNECTED_DEVICE_INFOMATION_FOR_CLASSIC | | |

Not advertised (so do NOT use): 0xF3 ASSIGNABLE_SETTING (L/R touch presets), 0xE3 (LDAC-status connection mode),
0x28 battery-with-threshold, 0x21/0x22 L/R & case battery, 0x24 plain AUTO_POWER_OFF, 0x6D noise-adaptation NC/ASM.

### 1.3 Table 2 support functions (COMMAND_2 / 0x0E): `06 00` -> `07 00 <count> {id,prio}*` (L2:687-709; LV2:255-310)
Same layout on type 0x0E; ids are t2::FunctionType. Not captured for XM5 — UNVERIFIED which are present; expected:
0x30/0x32 PAIRING_DEVICE_MANAGEMENT(_WITH_BLUETOOTH_CLASS_OF_DEVICE)_CLASSIC_BT, 0x31 SOURCE_SWITCH_CONTROL,
0x41/0x42 VOICE_GUIDANCE_..._SUPPORT_LANGUAGE_SWITCH(_AND_VOLUME_ADJUSTMENT), 0x50/0x52 SAFE_LISTENING_HBS_1/2.
Everything in section 3 (multipoint, voice guidance, safe listening) runs on 0x0E.

### 1.4 libmdr init order (LH:7-244), then sync (LH:246-301)
1. `0C: 00 00` (await RET) 2. `02 00` 3. `04 02`, `04 01`, `04 03` (fw, model, series/color) 4. `06 00` (await),
then `0E: 06 00` if T2 supported 5. per GENERAL_SETTING_n present: `d0 dn 01` (cap, lang=ENGLISH) + `d6 dn`
6. `e0 01` (DSEE capability) 7. `94 00 00` (enable FIXED_MESSAGE alerts) 8. `12 02` (codec)
9. `a6 01` (track metadata), `a6 20` (volume), `a2 01` (play state) 10. `66 17` (NC/ASM)
11. `0E: 32 02`, `0E: 36 02` (pairing mode, paired list; or type 00 if only 0x30 supported) 12. `0E: 36 01` (source switch)
13. `f6 0c`, `fa 0c` (speak-to-chat) 14. `52 00`, `56 00` (EQ) 15. `e6 00` (connection mode)
16. `e2 01`, `e6 01` (DSEE) 17. `66 30` (NC/AMB button) 18. `26 05` (auto power off) 19. `f6 01` (pause when removed)
20. `0E: 46 01`, `0E: 46 20` (voice guidance on/off, volume) 21. raw `c4 01 00` (LOG_SET_STATUS, enables JSON logs)
Sync (periodic): `22 00` battery; `0E: 5a 00` safe-listening level. Gadgetbridge init (GB1:767-818) is the same idea:
`04 02`, `12 02`, then per-capability GETs.

## 2. Table 1 (type 0x0C) feature layouts

Common enums (LV2:14-59, L1): EnableDisable `00`=ENABLE/`01`=DISABLE; OnOffSettingValue `00`=ON/`01`=OFF (REVERSED vs
intuition — see section 4); NcAsmOnOffValue `00`=OFF/`01`=ON (L1:1156-1161, NOT reversed).

### 2.1 Device info (L1:3464-3472, 3510-3568)
- `04 01` -> `05 01 <len><modelName>`; `04 02` -> `05 02 <len><fwVersion>`; `04 03` -> `05 03 <series> <color>`.
- ModelSeries (L1:1107-1121): 00 NO_SERIES, 10 EXTRA_BASS, 11 ULT, 20 HEAR, 30 PREMIUM, 40 SPORTS, 50 CASUAL,
  60 LINK_BUDS, 70 NECKBAND, 80 LINKPOD, 90 GAMING. ModelColor (LV2:21-52): 00 DEFAULT, 01 BLACK, 02 WHITE, 03 SILVER,
  04 RED, 05 BLUE, 06 PINK, 07 YELLOW, 08 GREEN, 09 GRAY, 0A GOLD, 0B CREAM, 0C ORANGE, 0D BROWN, 0E VIOLET, 0x1n = "_I".
- GB parses fw the same way (GB1:1186-1205: `05 02 <len> <ascii>`).

### 2.2 Battery (L1:6498-6507, 6977-6990, 6616-6628; PowerInquiredType L1:1323-1342)
- GET `22 00` -> RET `23 00 <level:0..100> <charging>`; NOTIFY `25 00 <level> <charging>`.
- BatteryChargingStatus (L1:312-319): `00` NOT_CHARGING, `01` CHARGING, `02` UNKNOWN, `03` CHARGED.
- Captured `23 00 29 00` = 41 %, not charging. GB treats only `01` as charging (GB1:1096).
- Other inquired types (not on XM5): 01 L/R (`23 01 L Lchg R Rchg`), 02 cradle, 08/09/0A "with threshold" variants add a
  trailing threshold byte (L1:7008-7023).

### 2.3 NC / Ambient Sound (NcAsm block 0x60..0x69; L1:1130-1147 inquired types)
XM5 advertises 0x6B -> inquired type **0x17** (MODE_NC_ASM_DUAL_NC_MODE_SWITCH_AND_ASM_SEAMLESS). `66 15` gets no reply
because 0x15 (AUTO variant) is not supported.
- GET `66 17` -> RET `67 17 <valueChangeStatus> <ncAsmTotalEffect> <ncAsmMode> <ambientSoundMode> <level>`
  (L1:5304-5322); NOTIFY `69 17 ...` same body (L1:4924-4942); SET `68 17 ...` same body (L1:5611-5629).
  - valueChangeStatus (L1:1727-1732): `00` UNDER_CHANGING (slider being dragged), `01` CHANGED (final). Send `01`.
  - ncAsmTotalEffect (L1:1156-1161): `00` OFF (everything off), `01` ON.
  - ncAsmMode (L1:1149-1154): `00` NC, `01` ASM (ambient).
  - ambientSoundMode (L1:221-226): `00` NORMAL, `01` VOICE (focus on voice).
  - level: 0..20 ambient level (GB2:835 validates 0..20; range is advertised by `60 17` -> `61 17 <count>{asmMode, min, max, step}*`, L1:9880-9889, 2315-2322, LV2:93-100).
  - Captured `67 17 01 01 01 01 11` = CHANGED, effect ON, mode ASM, focus-on-voice ON, level 17.
  - Mapping: OFF = `68 17 01 00 00 <focus> <lvl>`; NC = `68 17 01 01 00 <focus> <lvl>`; AMBIENT = `68 17 01 01 01 <focus> <lvl>`
    (GB2:86-117 builds exactly this 7-byte form when no wind-noise byte).
- Wind-noise variant: NOT on XM5. Types 0x16 and 0x14 insert an NcValue byte after ncAsmMode
  (`... <mode> <ncValue> <asmMode> <level>`, 8 bytes; NcValue L1:1184-1193: 00 OFF, 01 ON_SINGLE, 02 ON_DUAL, 03 AUTO...)
  — this is GB's "0x02/0x03 wind noise" byte (GB2:105-111, 800-809). Type 0x19 (_NA) appends `<autoAsmOnOff> <noiseAdaptiveSensitivity>` (L1:5324-5346).
- Type 0x22 ASM_SEAMLESS (no NC): `67 22 <chg> <effect> <asmMode> <level>` (L1:5286-5302).

### 2.4 NC/AMB button cycle (cap 0x69; NcAsm inquired type 0x30 NC_AMB_TOGGLE; L1:5393-5403, 5700-5710)
`66 30` -> `67 30 <Function>`; SET `68 30 <Function>`; NOTIFY `69 30 <Function>`.
Function (L1:889-938): `01` NC_ASM_OFF (cycle NC/AMB/OFF), `02` NC_ASM, `03` NC_OFF, `04` ASM_OFF, `00` NO_FUNCTION.
(GB2 instead does this through SYSTEM_SET_EXT_PARAM assignable settings `fc 03 01 00 01 00 <fn>`, GB2:479-492; that path
needs cap 0xF3, which XM5 does not advertise — prefer `68 30`.)

### 2.5 Equalizer (EqEbb block 0x50..0x5B; inquired type 0x00 PRESET_EQ; L1:735-751)
- GET `56 00` -> RET `57 00 <presetId> <n:u8> <band:u8>*n` (EqParam L1:4055-4061, RetParamEq L1:9746-9755). NOTIFY `59 00 ...`.
- Captured `57 00 a1 06 0f 09 0d 0e 06 0a`: preset 0xA1, 6 bands. With n==6, band[0] is **Clear Bass** and the rest are
  400 Hz/1 k/2.5 k/6.3 k/16 k; value = byte - 10 (range -10..+10) (LH1:850-858; GB1:1168-1173). Here: CB +5, -1, +3, +4, -4, 0.
  With n==10 (other models) offset is byte - 6, no Clear Bass (LH1:860-873). n==0: preset only.
- EqPresetId (L1:753-814): 00 OFF, 01 ROCK, 02 POP, 03 JAZZ, 04 DANCE, 05 EDM, 06 R_AND_B_HIP_HOP, 07 ACOUSTIC,
  10 BRIGHT, 11 EXCITED, 12 MELLOW, 13 RELAXED, 14 VOCAL, 15 TREBLE, 16 BASS, 17 SPEECH, 20 GAMING_EQ, 21-23 FPS_1..3,
  30 HEAVY, 31 CLEAR, 32 HARD, 33 SOFT, A0 CUSTOM, A1..A5 USER_SETTING1..5 ("Custom 1/2"), B0..BB ARTIST_COLLAB, FF UNSPECIFIED.
- Available presets: `50 00` -> `51 00 <band:u8> <step:u8> <n:u8> {presetId, <len><name>}*n` (L1:9673-9687; EqPreset L1:4075-4081).
  Band frequencies: `5a 00` -> `5b 00 <n> {infoType, value}*n` (L1:9706-9716; infoType 01=Hz 02=kHz, L1:727-733).
  Availability: `52 00` -> `53 00 <EnableDisable>` (L1:3925-3935); NOTIFY `55 00 <ed>`.
- SET preset: `58 00 <presetId> 00` (EqEbbSetParamEq with empty bandSteps, L1:9797-9807; GB2:529-539 sends exactly this).
- SET custom bands: `58 00 <presetId> 06 <cb+10> <b400+10> <b1k+10> <b2.5k+10> <b6.3k+10> <b16k+10>` (LH:651-672, GB2:542-559).
  GB uses presetId `a0`; libmdr echoes the currently selected id (`a1`). Recommend echoing the id from the last RET
  (device reported A1). Re-GET `56 00` afterwards (libmdr does, LH:646/693). Type 0x31 CUSTOM_EQ (`58 31 <n> <bands>`,
  L1:9769-9779) exists but is for cap 0x55 (not on XM5) — UNVERIFIED on XM5.

### 2.6 DSEE (Audio block 0xE0..0xE9; AudioInquiredType 0x01 UPSCALING; L1:262-277)
- Capability `e0 01` -> `e1 01 <UpscalingType>` (00 DSEE_HX, 01 DSEE, 02 DSEE_HX_AI, 03 DSEE_ULTIMATE; L1:2748-2758, 1711-1718).
- Status `e2 01` -> `e3 01 <EnableDisable>` (available or not, L1:2928-2938).
- GET `e6 01` -> `e7 01 <UpscalingTypeAutoOff>`; SET `e8 01 <v>`; NOTIFY `e9 01 <v>`. `00`=OFF, `01`=AUTO (=on)
  (L1:1720-1725, 2876-2886, 3146-3156). GB2:273-282 sends `e8 01 01` for enabled — consistent (this one is NOT reversed).
- Effect indicator (cap 0x13): `12 03` -> `13 03 <effectType> <effectStatus 00 OFF/01 VALID/02 INVALID>` (L1:3405-3417).

### 2.7 Connection priority (cap 0xE1; AudioInquiredType 0x00 CONNECTION_MODE)
- GET `e6 00` -> `e7 00 <PriorMode>`; SET `e8 00 <PriorMode>`; NOTIFY `e9 00 <PriorMode>` (L1:2799-2809; NtfyParamConnection L1:2607-2617).
  PriorMode (L1:1399-1405): `00` SOUND_QUALITY_PRIOR (LDAC), `01` CONNECTION_QUALITY_PRIOR (stable), `02` LOW_LATENCY (beta).
- LDAC-status variant (cap 0xE3, NOT advertised by XM5): inquired type `02`: `e6 02` -> `e7 02 <PriorMode>`; `e8 02 <PriorMode>`;
  status `e2 02` -> `e3 02 <status> <ldacEnable>` (L1:2812-2822, 2969-2981). GB2:235-258 uses subtype 0x02 unconditionally;
  on XM5 use 0x00 first. NOTE: libmdr's generated `AudioSetParamConnection` defaults `type` to 0x05 (L1:3059) and
  RequestCommitV2 does not override it (LH:703-706) — looks like a codegen bug; send `e8 00`.

### 2.8 Speak-to-Chat (cap 0xFC; SystemInquiredType 0x0C SMART_TALKING_MODE_TYPE2; L1:1585-1605)
- Enable: `f6 0c` -> `f7 0c <onOff> <previewModeOnOff>` (L1:8706-8718); SET `f8 0c <onOff> <preview>` (L1:9036-9048);
  NOTIFY `f9 0c <onOff> <preview>`. OnOffSettingValue: `00`=ON, `01`=OFF. libmdr sends preview=`01` (OFF) (LH:578-582);
  GB2:143-153 sends `f8 0c <en?00:01> 01` — identical.
- Config: `fa 0c` -> `fb 0c <detectSensitivity> <modeOutTime>` (L1:8580-8592); SET `fc 0c <sens> <time>` (L1:8920-8932).
  DetectSensitivity (L1:604-610): 00 AUTO, 01 HIGH, 02 LOW. ModeOutTime (L1:1098-1105): 00 FAST(~5s), 01 MID(~15s),
  02 SLOW(~30s), 03 NONE (don't auto-close). GB2:167-188 identical.
- Status (effect active): `f2 0c` -> `f3 0c <EnableDisable> <effectStatus 00 NOT_ACTIVE/01 ACTIVE>` (L1:8834-8846).

### 2.9 Auto power off (cap 0x25; PowerInquiredType 0x05 AUTO_POWER_OFF_WEARING_DETECTION)
- GET `26 05` -> `27 05 <current> <lastSelected>`; SET `28 05 <current> <lastSelected>`; NOTIFY `29 05 ...` (L1:6898-6910, 7185-7197, 6536-6548).
- AutoPowerOffWearingDetectionElements (L1:290-300): 00 5 min, 01 30 min, 02 60 min, 03 180 min, 04 15 min,
  `10` POWER_OFF_WHEN_REMOVED_FROM_EARS, `11` DISABLE. libmdr sends lastSelected=`00` (LH:766-767); the app sends the previous
  timed value — UNVERIFIED which the device prefers; echoing the value from the last RET is safest. GB2:296-306 same shape.
- Capability `20 05` -> `21 05 <n> <elem>*n` lists allowed values (L1:6833-6842).

### 2.10 Voice guidance -> Table 2, see 3.3. Voice assistant (cap 0xF4; SystemInquiredType 0x04)
`f6 04` -> `f7 04 <VoiceAssistant>`; SET `f8 04 <VoiceAssistant>` (L1:8721-8731, 9051-9061). VoiceAssistant (L1:1739-1749):
30 VOICE_RECOGNITION (phone default), 31 GOOGLE_ASSISTANT, 32 AMAZON_ALEXA, 33 TENCENT_XIAOWEI, 34 SONY_VOICE_ASSISTANT, FF NO_FUNCTION.

### 2.11 Touch panel / assignable controls
- L/R preset assignment (SystemInquiredType 0x03) requires cap 0xF3 — absent on XM5. Layout for reference:
  `f6 03` -> `f7 03 <n> <Preset>*n`; SET `f8 03 <n> <Preset>*n` (L1:8629-8638, 8946-8955). Preset (L1:1358-1388):
  00 AMBIENT_SOUND_CONTROL, 10 VOLUME_CONTROL, 20 PLAYBACK_CONTROL, 35 AMBIENT_SOUND_CONTROL_QUICK_ACCESS, 36 QUICK_ACCESS, FF NO_FUNCTION.
  Per-preset action table: `fa 03` -> `fb 03 <n>{preset, <m>{action, function}*m}*n` (L1:10148-10157, 9573-9580, 2335-2343);
  SET `fc 03 ...` same; Action: 00 single, 01 double, 02 triple, 03 repeat, 10 single+hold, 11 double+hold (L1:9-20).
- Quick Access (cap 0xFD; type 0x0D): `f6 0d` -> `f7 0d <n> <fn>*n` (n=2: double tap, triple tap); SET `f8 0d 02 <dbl> <tri>`
  (L1:8694-8703, 9011-9020; GB2:443-465). Function values from the Function enum (e.g. 42 SPTF_ONE_TOUCH, 00 NO_FUNCTION) — UNVERIFIED.
  Capability `f0 0d` -> `f1 0d <key> <keyType> <n>{...}` (L1:10136-10145, 9990-9999).
- Touch sensor on/off on XM5 = GENERAL_SETTING_2 (see 2.14).

### 2.12 Pause when removed (cap 0xF1; SystemInquiredType 0x01 PLAYBACK_CONTROL_BY_WEARING)
`f6 01` -> `f7 01 <OnOffSettingValue>`; SET `f8 01 <v>`; NOTIFY `f9 01 <v>` (L1:8668-8678, 8985-8995). `00`=ON, `01`=OFF
(LH:795-797; GB2:506-514 "reversed").

### 2.13 Power off (cap 0x23; PowerInquiredType 0x03)
`24 03 01` (PowerSetStatusPowerOff, PowerOffSettingValue USER_POWER_OFF=`01`, L1:7252-7262, 1344-1349; GB2:686-695 identical).
Device ACKs then disconnects. Factory/settings reset: `f8 09 <ResetType 00 settings/01 factory>` (L1:9023-9033; GB2:711-720).

### 2.14 General settings (caps 0xD1, 0xD2; block 0xD0..0xD9; L1:940-968)
Device-described boolean toggles; on XM5: D1 = GB "WideAreaTap"/"ConnectTwoDevices" (multipoint on/off), D2 = GB "touch sensor
control panel" (GB2:309-330, 586-607, 1227-1259). Labels come from the device:
- `d0 <dn> <DisplayLanguage 01=EN>` -> `d1 <dn> <settingType> <stringFormat> <len><subject> <len><summary>` (L1:4127-4137, 4218-4232);
  LIST_TYPE (01) adds `<len>...` elements (L1:9822-9834).
- `d6 <dn>` -> `d7 <dn> 00 <GsSettingValue>` ; SET `d8 <dn> 00 <v>` ; NOTIFY `d9 <dn> 00 <v>` (L1:4265-4277, 4321-4333).
  GsSettingValue (L1:956-961): `00`=ON, `01`=OFF (reversed). GB2's `d8 d1 00 <en?00:01>` matches.
- After toggling multipoint the device may raise a FIXED_MESSAGE alert that must be answered (2.17).

### 2.15 Playback status / metadata / volume (cap 0xA1; PlayInquiredType L1:1260-1271)
- Status: `a2 01` -> `a3 01 <EnableDisable> <PlaybackStatus> <MusicCallStatus>` (L1:7449-7463); NOTIFY `a5 01 ...`.
  PlaybackStatus (L1:1307-1314): 00 UNSETTLED, 01 PLAY, 02 PAUSE, 03 STOP. MusicCallStatus: 00 MUSIC, 01 CALL.
- Control: `a4 01 00 <PlaybackControl>` (status=ENABLE, L1:8010-8022; LH:450-455). PlaybackControl (L1:1284-1297):
  01 PAUSE, 02 TRACK_UP, 03 TRACK_DOWN, 06 STOP, 07 PLAY, 08 FF, 09 REW, 00 KEY_OFF.
- Metadata: `a6 01` -> `a7 01 {<nameStatus> <len><utf8>}x4` (4 fixed PlaybackName entries, L1:10002-10011, 6467-6474);
  NOTIFY `a9 01 ...`. Index 0 title, 1 album, 2 artist (LH1:350-352); index 3 UNVERIFIED (likely genre).
  PlaybackNameStatus: 00 UNSETTLED, 01 NOTHING, 02 SETTLED.
- Volume: `a6 20` -> `a7 20 <vol:u8>`; SET `a8 20 <vol>`; NOTIFY `a9 20 <vol>` (MUSIC_VOLUME=0x20, L1:7361-7371, 7986-7996; LH:437-441).
  Range 0..volumeStepForMusic from `a0 01` -> `a1 01 <stepMusic> <stepCall>` (L1:7309-7321). Call volume: type `21`.

### 2.16 Codec (cap 0x12; CommonInquiredType 0x02 AUDIO_CODEC; L1:538-551)
`12 02` -> `13 02 <AudioCodec>`; NOTIFY `15 02 <AudioCodec>` (L1:3353-3363, 3227-3237). AudioCodec (L1:228-239):
00 UNSETTLED, 01 SBC, 02 AAC, 10 LDAC, 20 APT_X, 21 APT_X_HD, 30 LC3, FF OTHER. GB2:197-205 identical.

### 2.17 Alerts (cap 0x90 FIXED_MESSAGE; ALERT block 0x90..0x99; AlertInquiredType 0x00)
- Enable at init: `94 00 00` (AlertSetStatusFixedMessage, status ENABLE, L1:2289-2299; LH:87-88).
- Device -> `99 00 <AlertMessageType> <AlertActionType>` (L1:2078-2090). ActionType (L1:47-53): 00 CONFIRMATION_ONLY, 01 POSITIVE_NEGATIVE.
- Reply: `98 00 <AlertMessageType> <AlertAction 00 NEGATIVE / 01 POSITIVE>` (L1:2208-2220, 40-45).
  GB2's "SYSTEM_CONTROL_SET" `98 00 06 01` / `98 00 16 01` / `98 00 1e|29 01` (GB2:380-405, 698-708) are exactly these replies:
  message 06 = DISCONNECT_CAUSED_BY_CHANGING_MULTIPOINT_LDAC_DISABLE, 07 = ..._MULTIPOINT, 16 = CAUTION_FOR_CHANGE_VOICE_ASSISTANT,
  1E = CAUTION_FOR_DISABLE_SAR_GM1, 29 = CANT_USE_LDAC_WHILE_GATT_IS_ON (L1:98-207). Answer POSITIVE to let the change apply.

### 2.18 GATT connectable / "service link" (cap 0xB2; SAR block 0xB0..0xB9; SARAutoPlayInquiredType 0x10)
`b6 10` -> `b7 10 <OnOffSettingValue>`; SET `b8 10 <v>` (L1:7645-7655, 7708-7718, 1451-1460). `00`=ON. GB2:357-377 identical.

## 3. Table 2 (type 0x0E) feature layouts

### 3.1 Multipoint / paired device list (PERI block 0x30..0x3D; PeripheralInquiredType L2:331-338)
Inquired type `02` if T2 cap 0x32/0x33 present, else `00` (LH:124-156, 489-513). Both examples below use `02`.
- Pairing mode status: `32 02` -> `33 02 <btMode> <EnableDisable>`; SET `34 02 <btMode> 00`; NOTIFY `35 02 ...`
  (L2:1774-1786, 1872-1884). PeripheralBluetoothMode (L2:324-329): 00 NORMAL, 01 INQUIRY_SCAN (pairing).
- Paired list: `36 02` -> `37 02 <n> {mac:17 ascii bytes, connectedStatus:u8, cod:u24BE, <len><name>}*n <playbackrightDevice:u8>`
  (L2:4380-4391, 1542-1550). With type `00` the CoD field is absent (L2:1553-1560, 4366-4377). NOTIFY `39 02 ...` same.
  connectedStatus: 0 = not connected, otherwise a connection index; the device whose connectedStatus == playbackrightDevice
  is the active A2DP source (LH2:143-148). MAC is 17 ASCII chars ("AA:BB:CC:DD:EE:FF" — exact case UNVERIFIED).
- Connect / disconnect / unpair: `3c 02 <ConnectivityActionType> <mac:17 ascii>` (L2:1800-1811); ConnectivityActionType
  (L2:134-140): 00 DISCONNECT, 01 CONNECT, 02 UNPAIR. Result NOTIFY `3d 02 <action> <PeripheralResult> <mac:17>` (L2:1607-1620;
  PeripheralResult L2:340-359: 00/10/20/30 = success for disc/conn/unpair/pair, x1 error, x2 in progress, x3 busy).
- Switch playback source (T2 cap 0x31): `36 01` -> `37 01 <value 0/1>`; SET `38 01 <value>` (L2:1751-1760, 1849-1858;
  meaning: 1 = auto source switch enabled, UNVERIFIED); `3c 01 <mac:17>` = hand A2DP over to that device (L2:1814-1823);
  result NOTIFY `3d 01 <SourceSwitchControlResult> <mac:17>` (L2:1623-1634; 00 SUCCESS, 01 FAIL, 02 FAIL_CALLING, 03 FAIL_A2DP_NOT_CONNECT).
- Capability `30 02` -> `31 02 <maxPaired> <maxConnected> <fileTransferInMulti>` (L2:1711-1725).
- "Connect to 2 devices" toggle itself is a Table-1 GENERAL_SETTING (2.14), not a PERI command.

### 3.2 Safe listening (T2 caps 0x50..0x53; SafeListeningInquiredType L2:432-441: 00 HBS_1, 02 HBS_2)
`5a <t>` -> `5b <t> <levelPerPeriod:u8> <errorCause>` (L2:2398-2410); SET `58 <t> <safeListeningMode> <previewMode>`
(OnOff, `00`=ON; L2:2505-2517); NOTIFY `59 <t> ...`.

### 3.3 Voice guidance (T2 caps 0x40..0x43; VoiceGuidanceInquiredType L2:606-618)
- On/off: `46 01` -> `47 01 <OnOffSettingValue>` (L2:4071-4081) or `47 01 <onOff> <VoiceGuidanceLanguage>` when the
  language-switch variant is used (L2:4084-4096; language L2:620-639). SET `48 01 <onOff>` (L2:4205-4215) or
  `48 01 <onOff> <lang>` (L2:4231-4243). `00`=ON. GB2:633-653 uses subtype 01 and calls it "reversed" — same polarity.
  Type `03` ONLY_ON_OFF_SETTING is the fallback for devices without MTK transfer (L2:4099-4109).
- Volume: `46 20` -> `47 20 <vol:int8 -2..+2>`; SET `48 20 <vol:int8> <feedbackSound 00=ON>` (L2:4112-4122, 4246-4258).
  libmdr sends feedbackSound ON (LH:826); GB2:667-677 sends `48 20 <vol> 00` — same. Requires T2 cap 0x42 (LH:819-820) — UNVERIFIED on XM5.

## 4. Polarity and "must echo" notes
- Every SET must repeat the inquired-type byte (byte 1) of the matching GET/RET; RET/NOTIFY also carry it. Dispatch on
  bytes 0 AND 1 (libmdr `ReadEnumTag`, LH1:29,61,90...).
- REVERSED (0 = on): OnOffSettingValue (LV2:54-59) — speak-to-chat, pause-when-removed, head gesture, voice guidance, GATT,
  BGM; GsSettingValue (L1:956-961) — general settings; EnableDisable (LV2:14-19) — status/availability flags.
- NOT reversed (1 = on): NcAsmOnOffValue (`ncAsmTotalEffect`), UpscalingTypeAutoOff (AUTO=1), BatteryChargingStatus,
  PeripheralBluetoothMode, AlertAction POSITIVE=1, PowerOffSettingValue USER=1.
- 0xFF = OUT_OF_RANGE for almost every enum; treat as "unknown".
- ASM level: send valueChangeStatus `00` while dragging, `01` for the final value (GB2:91 comment; L1:1727-1732).

## 5. Unverified / open items
- Table-2 support list of the XM5 (which pairing-management and voice-guidance variants are advertised).
- Auto-power-off `lastSelected` semantics; Quick Access function codes; PlaybackName[3] meaning; MAC string case.
- Whether XM5 accepts EQ SET with preset A0 vs A1 (device reports A1); CUSTOM_EQ type 0x31.
- libmdr `AudioSetParamConnection` default type 0x05 (likely bug) — use `e8 00`.
