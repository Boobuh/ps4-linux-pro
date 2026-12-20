// License: GPL-3.0

#include "Controller.h"

#ifndef PS4LINUX_TV_REMOTE_INPUT
#define PS4LINUX_TV_REMOTE_INPUT 0
#endif

#include <orbis/Keyboard.h>
#include <orbis/Pad.h>
#include <orbis/SystemService.h>
#include <orbis/UserService.h>
#include <orbis/libkernel.h>
#include <orbis/_types/errors.h>
#include <orbis/_types/keyboard.h>
#include <orbis/_types/sys_service.h>
#include <orbis/_types/user.h>

#include <cstring>

#include "AppFileLog.h"
#include "SystemServiceRuntime.h"
#include "libLog.h"

#ifndef ORBIS_USER_SERVICE_USER_ID_EVERYONE
#define ORBIS_USER_SERVICE_USER_ID_EVERYONE 0xFE
#endif

static constexpr uint8_t kStickLow = 0x40;
static constexpr uint8_t kStickHigh = 0xC0;

// USB HID usage IDs (keyboard page) — match OrbisKeyboardData.keycodes.
static constexpr uint16_t kHidA = 4;
static constexpr uint16_t kHidD = 7;
static constexpr uint16_t kHidR = 21;
static constexpr uint16_t kHidS = 22;
static constexpr uint16_t kHidW = 26;
static constexpr uint16_t kHidSpace = 44;
static constexpr uint16_t kHidF5 = 62;
static constexpr uint16_t kHidRight = 79;
static constexpr uint16_t kHidLeft = 80;
static constexpr uint16_t kHidDown = 81;
static constexpr uint16_t kHidUp = 82;
static constexpr uint16_t kHidDigit1 = 30; // top-row 1..0 = 30..39
static constexpr uint16_t kHidDigit0 = 39;
static constexpr uint16_t kHidNumpadEnter = 88;
static constexpr uint16_t kHidNumpad1 = 89;
static constexpr uint16_t kHidNumpad2 = 90;
static constexpr uint16_t kHidNumpad3 = 91;
static constexpr uint16_t kHidNumpad4 = 92;
static constexpr uint16_t kHidNumpad6 = 94;
static constexpr uint16_t kHidNumpad7 = 95;
static constexpr uint16_t kHidNumpad8 = 96;
static constexpr uint16_t kHidNumpad9 = 97;
static constexpr uint16_t kHidNumpad0 = 98;

/// HID usage → ASCII digit, or 0 if not a digit key.
static char hidUsageToDigit(uint16_t usage) {
  if (usage >= kHidDigit1 && usage <= kHidDigit0) {
    return usage == kHidDigit0 ? '0' : static_cast<char>('1' + (usage - kHidDigit1));
  }
  if (usage >= kHidNumpad1 && usage <= kHidNumpad9) {
    return static_cast<char>('1' + (usage - kHidNumpad1));
  }
  if (usage == kHidNumpad0 || usage == ORBIS_KEYBOARD_KEY_NUMPAD_0) {
    return '0';
  }
  return 0;
}

static bool isTextEntryExclusiveUsage(uint16_t usage) {
  if (hidUsageToDigit(usage) != 0) {
    return true;
  }
  return usage == ORBIS_KEYBOARD_KEY_BACKSPACE || usage == ORBIS_KEYBOARD_KEY_DELETE;
}

// After the first click (rising edge), wait this long before auto-repeat.
// USB keyboard is strictly edge-triggered (one push = one input, no hold/auto-repeat).

/// WinePS4 / Kyty layout — OpenOrbis OrbisKeyboardData matches count@20 / keys@32;
/// prefer this for `connected` and a 16-key cap.
struct Ps4KeyboardState {
  uint64_t timestamp;
  uint8_t intercepted;
  uint8_t reserved1[7];
  uint8_t connected;
  uint8_t reserved2[3];
  int32_t count;
  uint32_t lights;
  uint32_t mods;
  uint16_t keys[16];
  uint8_t reserved3[32];
};
static_assert(sizeof(Ps4KeyboardState) == 96, "libSceKeyboard state size");

#if PS4LINUX_TV_REMOTE_INPUT
static constexpr unsigned int kTvRemoteOkMask = PS4LINUX_TV_REMOTE_OK_MASK;
#endif

static bool isPadHandle(int handle) { return handle >= 0; }

#if PS4LINUX_TV_REMOTE_INPUT
/// Bravia Sync: Menu Right = Cross/OK, Menu Left = Circle/Back. Strip L/R so they
/// do not also act as D-pad in AdjustInstallGb (Up/Down cover that on remote).
static unsigned int mapTvRemoteButtons(unsigned int raw) {
  raw = ps4linuxNormalizePadButtons(raw);
  unsigned int cleaned =
      raw & ~ORBIS_PAD_BUTTON_PLAYSTATION & ~PS4LINUX_TV_REMOTE_OPTIONS_KEY_MASK;
  unsigned int mapped = cleaned;
  if ((cleaned & (ORBIS_PAD_BUTTON_RIGHT | kTvRemoteOkMask)) != 0) {
    mapped |= ORBIS_PAD_BUTTON_CROSS;
  }
  if ((cleaned & (ORBIS_PAD_BUTTON_LEFT | ORBIS_PAD_BUTTON_CIRCLE)) != 0) {
    mapped |= ORBIS_PAD_BUTTON_CIRCLE;
  }
  mapped &= ~(ORBIS_PAD_BUTTON_LEFT | ORBIS_PAD_BUTTON_RIGHT);
  return mapped;
}
#endif

unsigned int Controller::MenuConfirmButton() const {
  return m_EnterIsCross ? ORBIS_PAD_BUTTON_CROSS : ORBIS_PAD_BUTTON_CIRCLE;
}

unsigned int Controller::MenuBackButton() const {
  return m_EnterIsCross ? ORBIS_PAD_BUTTON_CIRCLE : ORBIS_PAD_BUTTON_CROSS;
}

/// Map USB HID usage → pad button for menu navigation.
unsigned int Controller::KeycodeToPadButton(uint16_t key) const {
  const uint16_t usage = static_cast<uint16_t>(key & 0xFF);
  if (usage == 0) {
    return 0;
  }
  switch (usage) {
  case ORBIS_KEYBOARD_KEY_RETURN:
  case kHidSpace:
  case kHidNumpadEnter:
    return MenuConfirmButton();
  case ORBIS_KEYBOARD_KEY_ESCAPE:
  case ORBIS_KEYBOARD_KEY_BACKSPACE:
  case ORBIS_KEYBOARD_KEY_DELETE:
    return MenuBackButton();
  case kHidUp:
  case kHidW:
  case ORBIS_KEYBOARD_KEY_HOME:
  case ORBIS_KEYBOARD_KEY_PGUP:
  case kHidNumpad8:
  case kHidNumpad7:
  case kHidNumpad9:
    return ORBIS_PAD_BUTTON_UP;
  case kHidDown:
  case kHidS:
  case ORBIS_KEYBOARD_KEY_END:
  case ORBIS_KEYBOARD_KEY_PGDOWN:
  case kHidNumpad2:
  case kHidNumpad1:
  case kHidNumpad3:
    return ORBIS_PAD_BUTTON_DOWN;
  case kHidLeft:
  case kHidA:
  case kHidNumpad4:
    return ORBIS_PAD_BUTTON_LEFT;
  case kHidRight:
  case kHidD:
  case ORBIS_KEYBOARD_KEY_TAB:
  case kHidNumpad6:
    return ORBIS_PAD_BUTTON_RIGHT;
  case kHidR:
  case kHidF5:
    return ORBIS_PAD_BUTTON_SQUARE;
  default:
    return 0;
  }
}

void Controller::SetTextEntryMode(bool enabled) {
  LockInput();
  m_TextEntryMode = enabled;
  m_TextCharPressed = 0;
  UnlockInput();
}

char Controller::TakeTextChar() {
  LockInput();
  const char c = m_TextCharPressed;
  m_TextCharPressed = 0;
  UnlockInput();
  return c;
}

Controller::Controller()
    : m_UserId(-1), m_PadId(-1), m_SystemStdPadId(-1), m_TvRemotePadId(-1),
      m_TvRemotePadOwned(false),
      m_KeyboardHandle(-1), m_LastKeyboardPadButtons(0), m_TextEntryMode(false), m_TextCharPressed(0),
      m_LastStandardButtons(0), m_LastSystemStdButtons(0), m_LastTvRemoteButtons(0),
      m_ButtonsPressed(0), m_ButtonsReleased(0),
      m_CurrentButtons(0), m_ButtonsHold(0), m_FramePressed(0), m_FrameReleased(0), m_FrameCurrent(0),
      m_FrameHold(0), m_InputMtxReady(false), m_SamplerThread(), m_SamplerRun(false), m_SamplerStarted(false),
      m_LastTvHomeRaw(false), m_EnterIsCross(true), m_MenuConfirmLatchFrames(0),
      m_TvRemoteDownHoldFrames(0), m_TvRemoteDownConfirmFired(false) {
  std::memset(m_KeyboardKeyDown, 0, sizeof(m_KeyboardKeyDown));
  std::memset(&m_PadData, 0, sizeof(m_PadData));

  EnsureUserServiceReady();

  int32_t enterAssign = ORBIS_SYSTEM_PARAM_ENTER_BUTTON_ASSIGN_CROSS;
  if (sceSystemServiceParamGetInt(ORBIS_SYSTEM_SERVICE_PARAM_ID_ENTER_BUTTON_ASSIGN, &enterAssign) == 0) {
    m_EnterIsCross = enterAssign == ORBIS_SYSTEM_PARAM_ENTER_BUTTON_ASSIGN_CROSS;
  }
  APP_LOG_INFO("Enter button assign: %s", m_EnterIsCross ? "Cross" : "Circle");

  if (scePadInit() != 0) {
    logKernel(LL_Debug, "%s", "Failed to initialize pad library!");
  } else {
    TryAttachInputDevices();
    (void)scePadSetProcessFocus();
  }

  TryAttachUsbKeyboard();

  APP_LOG_INFO("Input: ds4=%d systemStd=%d tvRemote=%d keyboard=%d user=%d tvInput=%d", m_PadId, m_SystemStdPadId,
               m_TvRemotePadId, m_KeyboardHandle, m_UserId, PS4LINUX_TV_REMOTE_INPUT);

  StartSampler();
}

// ---------------------------------------------------------------------------
// Input sampler: poll every device every ~8 ms, independent of render speed.
// Before: one poll per rendered frame (keyboard = state snapshot only), so a quick
// tap between two slow frames was lost and users had to HOLD buttons (2026-12-20).
// ---------------------------------------------------------------------------
static constexpr uint32_t kInputSampleUs = 8000;

void Controller::LockInput() {
  if (m_InputMtxReady) {
    (void)scePthreadMutexLock(&m_InputMtx);
  }
}

void Controller::UnlockInput() {
  if (m_InputMtxReady) {
    (void)scePthreadMutexUnlock(&m_InputMtx);
  }
}

void *Controller::SamplerThreadMain(void *arg) {
  Controller *self = static_cast<Controller *>(arg);
  while (self->m_SamplerRun) {
    self->LockInput();
    self->SampleInputsLocked(false);
    self->UnlockInput();
    (void)sceKernelUsleep(kInputSampleUs);
  }
  return nullptr;
}

void Controller::StartSampler() {
  if (scePthreadMutexInit(&m_InputMtx, nullptr, "ps4linuxInputMtx") != 0) {
    APP_LOG_WARN("Input sampler: mutex init failed — per-frame polling only");
    return;
  }
  m_InputMtxReady = true;
  m_SamplerRun = true;
  if (scePthreadCreate(&m_SamplerThread, nullptr, &Controller::SamplerThreadMain, this, "ps4linuxInput") != 0) {
    m_SamplerRun = false;
    APP_LOG_WARN("Input sampler: thread create failed — per-frame polling only");
    return;
  }
  m_SamplerStarted = true;
  APP_LOG_INFO("Input sampler: %u us poll (single press = click on every device)",
               static_cast<unsigned>(kInputSampleUs));
}

void Controller::StopSampler() {
  if (m_SamplerStarted) {
    m_SamplerRun = false;
    (void)scePthreadJoin(m_SamplerThread, nullptr);
    m_SamplerStarted = false;
  }
}

void Controller::SampleInputsLocked(bool setKeyboardFocus) {
  MergeStandardPadRead(m_PadId, m_LastStandardButtons, &m_PadData);
#if PS4LINUX_TV_REMOTE_INPUT
  if (m_SystemStdPadId >= 0 && m_SystemStdPadId != m_PadId) {
    MergeStandardPadRead(m_SystemStdPadId, m_LastSystemStdButtons, nullptr);
  }
  MergePadRead(m_TvRemotePadId, m_LastTvRemoteButtons, true, true);
#endif
  // USB keyboard always polled (independent of TV remote build flag).
  ReadKeyboardIntoState(setKeyboardFocus);
}

Controller::~Controller() {
  StopSampler();
  if (m_KeyboardHandle >= 0) {
    sceKeyboardClose(m_KeyboardHandle);
    m_KeyboardHandle = -1;
  }
#if PS4LINUX_TV_REMOTE_INPUT
  if (m_TvRemotePadOwned && m_TvRemotePadId >= 0) {
    scePadClose(m_TvRemotePadId);
  }
  if (m_SystemStdPadId >= 0 && m_SystemStdPadId != m_PadId) {
    scePadClose(m_SystemStdPadId);
  }
#endif
  if (m_PadId >= 0) {
    scePadClose(m_PadId);
  }
  if (m_InputMtxReady) {
    m_InputMtxReady = false;
    (void)scePthreadMutexDestroy(&m_InputMtx);
  }
}

bool Controller::HasAnyInputDevice() const {
#if PS4LINUX_TV_REMOTE_INPUT
  return m_PadId >= 0 || m_SystemStdPadId >= 0 || m_TvRemotePadId >= 0 || m_KeyboardHandle >= 0;
#else
  return m_PadId >= 0 || m_KeyboardHandle >= 0;
#endif
}

unsigned int Controller::AdjustFaceButtonFilter(unsigned int filter) const {
  if (!m_EnterIsCross && (filter & (ORBIS_PAD_BUTTON_CROSS | ORBIS_PAD_BUTTON_CIRCLE)) != 0) {
    filter ^= (ORBIS_PAD_BUTTON_CROSS | ORBIS_PAD_BUTTON_CIRCLE);
  }
  return filter;
}

unsigned int Controller::ButtonsWithStickAsDpad(const OrbisPadData &data) {
  unsigned int buttons = data.buttons;
  if (data.leftStick.y < kStickLow) {
    buttons |= ORBIS_PAD_BUTTON_UP;
  }
  if (data.leftStick.y > kStickHigh) {
    buttons |= ORBIS_PAD_BUTTON_DOWN;
  }
  if (data.leftStick.x < kStickLow) {
    buttons |= ORBIS_PAD_BUTTON_LEFT;
  }
  if (data.leftStick.x > kStickHigh) {
    buttons |= ORBIS_PAD_BUTTON_RIGHT;
  }
  return buttons;
}

void Controller::EnsureUserServiceReady() {
  OrbisUserServiceInitializeParams params {};
  params.priority = ORBIS_KERNEL_PRIO_FIFO_LOWEST;
  const int32_t initRc = sceUserServiceInitialize(&params);
  const uint32_t initErr = static_cast<uint32_t>(initRc);
  if (initErr != ORBIS_OK && initErr != ORBIS_USER_SERVICE_ERROR_ALREADY_INITIALIZED) {
    APP_LOG_WARN("UserServiceInitialize rc=0x%08x", initErr);
  }

  if (sceUserServiceGetInitialUser(&m_UserId) != ORBIS_OK || m_UserId < 0) {
    (void)sceUserServiceGetForegroundUser(&m_UserId);
  }
}

void Controller::TryAttachUsbKeyboard() {
  if (m_KeyboardHandle >= 0) {
    (void)sceKeyboardSetProcessFocus();
    return;
  }

  // Idempotent; modules already loaded in main.cpp.
  (void)sceKeyboardInit();

  const int32_t users[] = {
      m_UserId,
      ORBIS_USER_SERVICE_USER_ID_EVERYONE,
      static_cast<int32_t>(ORBIS_USER_SERVICE_USER_ID_SYSTEM),
  };

  for (int32_t user : users) {
    if (user < 0 && user != ORBIS_USER_SERVICE_USER_ID_EVERYONE &&
        user != static_cast<int32_t>(ORBIS_USER_SERVICE_USER_ID_SYSTEM)) {
      continue;
    }
    for (int index = 0; index < 4; index++) {
      const int h = sceKeyboardOpen(user, 0, index, nullptr);
      if (h >= 0) {
        m_KeyboardHandle = h;
        (void)sceKeyboardSetProcessFocus();
        APP_LOG_INFO("USB keyboard opened handle=%d user=%d index=%d", h, user, index);
        return;
      }
    }
  }
}

void Controller::TryAttachInputDevices() {
  if (m_UserId < 0) {
    return;
  }

  if (m_PadId < 0) {
    // Apollo / most homebrew: logged-in user, standard port (TV OK + DS4 on same handle).
    m_PadId = scePadOpen(m_UserId, ORBIS_PAD_PORT_TYPE_STANDARD, 0, NULL);
    if (m_PadId < 0) {
      m_PadId = scePadOpen(m_UserId, 0, 0, NULL);
    }
  }

#if PS4LINUX_TV_REMOTE_INPUT
  if (m_SystemStdPadId < 0) {
    for (int index = 0; index < 4 && m_SystemStdPadId < 0; index++) {
      int h = scePadOpen(ORBIS_USER_SERVICE_USER_ID_SYSTEM, ORBIS_PAD_PORT_TYPE_STANDARD, index, NULL);
      if (!isPadHandle(h)) {
        h = scePadGetHandle(ORBIS_USER_SERVICE_USER_ID_SYSTEM, ORBIS_PAD_PORT_TYPE_STANDARD, index);
      }
      if (!isPadHandle(h) && m_UserId >= 0) {
        h = scePadGetHandle(m_UserId, ORBIS_PAD_PORT_TYPE_STANDARD, index);
      }
      if (isPadHandle(h) && h != m_PadId) {
        m_SystemStdPadId = h;
        APP_LOG_INFO("System standard pad handle=%d index=%d (TV OK / CEC face buttons)", h, index);
      }
    }
  }

  if (m_TvRemotePadId < 0) {
    for (int index = 0; index < 4 && m_TvRemotePadId < 0; index++) {
      int tv = scePadOpen(ORBIS_USER_SERVICE_USER_ID_SYSTEM, ORBIS_PAD_PORT_TYPE_REMOTE_CONTROL, index, NULL);
      if (isPadHandle(tv)) {
        m_TvRemotePadId = tv;
        m_TvRemotePadOwned = true;
        APP_LOG_INFO("TV remote pad opened handle=%d index=%d (system/CEC dpad)", tv, index);
        break;
      }
      tv = scePadGetHandle(ORBIS_USER_SERVICE_USER_ID_SYSTEM, ORBIS_PAD_PORT_TYPE_REMOTE_CONTROL, index);
      if (isPadHandle(tv)) {
        m_TvRemotePadId = tv;
        APP_LOG_INFO("TV remote pad handle=%d index=%d (getHandle)", tv, index);
        break;
      }
    }
  }
#else
  APP_LOG_INFO("Input: safe mode — user standard pad only (TV remote disabled for CE-34878 recovery)");
#endif

  TryAttachUsbKeyboard();
}

void Controller::PulseMenuConfirm() {
  m_MenuConfirmLatchFrames = 24;
  m_ButtonsPressed |= MenuConfirmButton();
}

void Controller::ApplyPadSample(unsigned int actual, unsigned int &lastButtons, bool isTvRemote) {
#if !PS4LINUX_TV_REMOTE_INPUT
  (void)isTvRemote;
#endif
#if PS4LINUX_TV_REMOTE_INPUT
  const unsigned int rawActual = actual;
  const unsigned int normActual = ps4linuxNormalizePadButtons(actual);
  const unsigned int normLast = ps4linuxNormalizePadButtons(lastButtons);
  actual = normActual;
  const unsigned int logical = isTvRemote ? mapTvRemoteButtons(actual) : actual;
  const unsigned int lastLogical = isTvRemote ? mapTvRemoteButtons(normLast) : normLast;
#else
  const unsigned int normLast = lastButtons;
  const unsigned int logical = actual;
  const unsigned int lastLogical = normLast;
#endif

  m_CurrentButtons |= logical;
  m_ButtonsPressed |= logical & ~lastLogical;
  m_ButtonsReleased |= (~logical) & lastLogical;
  m_ButtonsHold |= logical & lastLogical;

#if PS4LINUX_TV_REMOTE_INPUT
  if (isTvRemote) {
    const unsigned int novel = actual & ~normLast;
    const bool homeRaw = ps4linuxIsTvRemoteHomeRaw(rawActual);
    if (homeRaw || (novel & ORBIS_PAD_BUTTON_PLAYSTATION) != 0) {
      SystemServiceNoteTvRemoteHomeIgnored();
      // Edge only — a stuck 0x80000000 bit used to log every sample (957 lines/session).
      if (!m_LastTvHomeRaw || (novel & ORBIS_PAD_BUTTON_PLAYSTATION) != 0) {
        APP_LOG_INFO("TV remote Home raw=0x%08x (ignored for menu)", rawActual);
      }
    }
    m_LastTvHomeRaw = homeRaw;
    if ((novel & PS4LINUX_TV_REMOTE_OPTIONS_KEY_MASK) != 0) {
      APP_LOG_INFO("TV remote Options (Triangle 0x1000) ignored raw=0x%08x", actual);
    }
    const unsigned int confirmNovel =
        novel & (ORBIS_PAD_BUTTON_RIGHT | PS4LINUX_TV_REMOTE_OK_MASK) & ~PS4LINUX_TV_REMOTE_HOME_MASK;
    const unsigned int cancelNovel = novel & PS4LINUX_TV_REMOTE_CANCEL_MASK;
    if (confirmNovel != 0 ||
        ((logical & ORBIS_PAD_BUTTON_CROSS) != 0 && (lastLogical & ORBIS_PAD_BUTTON_CROSS) == 0)) {
      PulseMenuConfirm();
      APP_LOG_INFO("TV remote Menu Right / OK = confirm raw=0x%08x novel=0x%08x", actual, confirmNovel);
    }
    if (cancelNovel != 0) {
      APP_LOG_INFO("TV remote Menu Left = cancel/back raw=0x%08x", actual);
    }
  } else
#endif
  {
    const unsigned int face =
        actual & (ORBIS_PAD_BUTTON_CROSS | ORBIS_PAD_BUTTON_CIRCLE | ORBIS_PAD_BUTTON_L3 | ORBIS_PAD_BUTTON_R3);
    const unsigned int facePrev =
        normLast & (ORBIS_PAD_BUTTON_CROSS | ORBIS_PAD_BUTTON_CIRCLE | ORBIS_PAD_BUTTON_L3 | ORBIS_PAD_BUTTON_R3);
    if ((face & ~facePrev) != 0) {
      PulseMenuConfirm();
      APP_LOG_INFO("Main pad face press 0x%08x (enter=%s)", face & ~facePrev, m_EnterIsCross ? "Cross" : "Circle");
    }
  }

  lastButtons = actual;
}

void Controller::MergeStandardPadRead(int handle, unsigned int &lastButtons, OrbisPadData *outLatestState) {
  if (!isPadHandle(handle)) {
    return;
  }

  OrbisPadData batch[32];
  const int got = scePadRead(handle, batch, 32);
  if (got > 0) {
    for (int i = 0; i < got; i++) {
      const unsigned int actual = ButtonsWithStickAsDpad(batch[i]);
      if (batch[i].connected != 0 || actual != 0) {
        ApplyPadSample(actual, lastButtons, false);
      }
    }
  }

  OrbisPadData data {};
  if (scePadReadState(handle, &data) != 0) {
    return;
  }

  const unsigned int actual = ButtonsWithStickAsDpad(data);
  // TV OK often appears here (Apollo path) even when connected==0 and CEC dpad is on REMOTE handle.
  if (data.connected != 0 || actual != 0) {
    ApplyPadSample(actual, lastButtons, false);
  }
  if (outLatestState != nullptr) {
    *outLatestState = data;
  }
}

void Controller::MergePadRead(int handle, unsigned int &lastButtons, bool allowDisconnected, bool isTvRemote) {
  if (!isPadHandle(handle)) {
    return;
  }

  if (isTvRemote) {
    OrbisPadData batch[32];
    for (int drain = 0; drain < 8; drain++) {
      const int got = scePadRead(handle, batch, 32);
      if (got <= 0) {
        break;
      }
      for (int i = 0; i < got; i++) {
        if (batch[i].connected == 0 && !allowDisconnected) {
          continue;
        }
        ApplyPadSample(batch[i].buttons, lastButtons, true);
      }
    }

    OrbisPadData data {};
    scePadReadState(handle, &data);
    if (allowDisconnected || data.connected != 0) {
      ApplyPadSample(data.buttons, lastButtons, true);
    }
    return;
  }
}

unsigned int Controller::GetCurrentButtonsPressed() { return m_FramePressed; }

void Controller::SetCurrentButtonsPressed(unsigned int p_Buttons) { m_FramePressed = p_Buttons; }

unsigned int Controller::GetCurrentButtonsReleased() { return m_FrameReleased; }

void Controller::SetCurrentButtonsReleased(unsigned int p_Buttons) { m_FrameReleased = p_Buttons; }

bool Controller::GetButtonHold(unsigned int p_Filter) {
  return (m_FrameHold & AdjustFaceButtonFilter(p_Filter)) != 0;
}

bool Controller::GetButtonPressed(unsigned int p_Filter) {
  return (m_FramePressed & AdjustFaceButtonFilter(p_Filter)) != 0;
}

bool Controller::GetButtonReleased(unsigned int p_Filter) {
  return (m_FrameReleased & AdjustFaceButtonFilter(p_Filter)) != 0;
}

bool Controller::GetMenuConfirmPressed() const {
  if (m_MenuConfirmLatchFrames > 0) {
    return true;
  }
  // Confirm only — never treat Esc/Back (cancel face) as OK.
  return (m_FramePressed & MenuConfirmButton()) != 0;
}

bool Controller::GetMenuBackPressed() const {
  return (m_FramePressed & MenuBackButton()) != 0;
}

void Controller::ConsumeMenuConfirm() {
  LockInput();
  m_MenuConfirmLatchFrames = 0;
  UnlockInput();
}

void Controller::ReadKeyboardIntoState(bool setFocus) {
  if (m_KeyboardHandle < 0) {
    return;
  }

  if (setFocus) {
    (void)sceKeyboardSetProcessFocus();
  }

  // WinePS4: only negative rc is failure (OpenOrbis stubs sometimes return >0).
  Ps4KeyboardState kbd {};
  int rc = sceKeyboardReadState(m_KeyboardHandle, reinterpret_cast<OrbisKeyboardData *>(&kbd));
  if (rc < 0) {
    rc = sceKeyboardReadState(m_KeyboardHandle, reinterpret_cast<OrbisKeyboardData *>(&kbd));
  }
  if (rc < 0) {
    return;
  }
  if (kbd.connected == 0) {
    m_LastKeyboardPadButtons = 0;
    std::memset(m_KeyboardKeyDown, 0, sizeof(m_KeyboardKeyDown));
    return;
  }

  // Idle often reports count=1 with keys[0]=0. Cap to 16 (USB boot protocol).
  bool downNow[256] {};
  int n = kbd.count;
  if (n < 0) {
    n = 0;
  }
  if (n > 16) {
    n = 16;
  }

  unsigned int kbHeld = 0;
  for (int i = 0; i < n; i++) {
    const uint16_t usage = static_cast<uint16_t>(kbd.keys[i] & 0xFF);
    if (usage == 0) {
      continue;
    }
    downNow[usage] = true;
    if (m_TextEntryMode && isTextEntryExclusiveUsage(usage)) {
      continue;
    }
    const unsigned int mapped = KeycodeToPadButton(usage);
    if (mapped != 0) {
      kbHeld |= mapped;
      m_CurrentButtons |= mapped;
    }
  }

  // Text-entry digits: rising edge on HID usage (not pad mask).
  for (unsigned usage = 0; usage < 256; usage++) {
    const uint16_t u = static_cast<uint16_t>(usage);
    if (!(m_TextEntryMode && isTextEntryExclusiveUsage(u))) {
      continue;
    }
    if (downNow[usage] && !m_KeyboardKeyDown[usage]) {
      const char digit = hidUsageToDigit(u);
      if (digit != 0) {
        m_TextCharPressed = digit;
      } else if (u == ORBIS_KEYBOARD_KEY_BACKSPACE || u == ORBIS_KEYBOARD_KEY_DELETE) {
        m_TextCharPressed = '\b';
      }
    }
  }

  // One click on rising edge of each pad bit — tap, not hold.
  const unsigned int kbPressed = kbHeld & ~m_LastKeyboardPadButtons;
  const unsigned int kbReleased = m_LastKeyboardPadButtons & ~kbHeld;
  m_ButtonsPressed |= kbPressed;
  m_ButtonsReleased |= kbReleased;

  static bool s_LoggedFirstKey = false;
  if (kbPressed != 0 && !s_LoggedFirstKey) {
    APP_LOG_INFO("USB keyboard pad edge 0x%x (held 0x%x)", kbPressed, kbHeld);
    s_LoggedFirstKey = true;
  }
  if ((kbPressed & MenuConfirmButton()) != 0) {
    PulseMenuConfirm();
  }

  // Strictly edge-triggered: no auto-repeat while a key is held.
  m_LastKeyboardPadButtons = kbHeld;
  std::memcpy(m_KeyboardKeyDown, downNow, sizeof(downNow));
}

#if PS4LINUX_TV_REMOTE_INPUT
void Controller::UpdateTvRemoteHoldConfirm() {
  if (m_TvRemotePadId < 0) {
    m_TvRemoteDownHoldFrames = 0;
    m_TvRemoteDownConfirmFired = false;
    return;
  }

  const unsigned int tvOnly = m_LastTvRemoteButtons & ~PS4LINUX_TV_REMOTE_HOME_MASK;
  const bool downHeld =
      (tvOnly & ORBIS_PAD_BUTTON_DOWN) != 0 && (tvOnly & ~ORBIS_PAD_BUTTON_DOWN) == 0;

  if (downHeld && !m_TvRemoteDownConfirmFired) {
    if (m_TvRemoteDownHoldFrames < 600) {
      m_TvRemoteDownHoldFrames++;
    }
    if (m_TvRemoteDownHoldFrames == 45) {
      PulseMenuConfirm();
      m_TvRemoteDownConfirmFired = true;
      APP_LOG_INFO("TV remote hold Down ~750ms = confirm (center OK not sent by TV)");
    }
  } else {
    m_TvRemoteDownHoldFrames = 0;
    if (!downHeld) {
      m_TvRemoteDownConfirmFired = false;
    }
  }
}
#else
void Controller::UpdateTvRemoteHoldConfirm() {
  (void)m_LastSystemStdButtons;
  (void)m_LastTvRemoteButtons;
  (void)m_TvRemoteDownHoldFrames;
  (void)m_TvRemoteDownConfirmFired;
  (void)m_TvRemotePadOwned;
  (void)m_LastTvHomeRaw;
}
#endif

void Controller::Update() {
  // Attach + sample + publish under the input lock (sampler thread uses the same handles).
  LockInput();
  static unsigned int s_AttachCounter = 0;
  s_AttachCounter++;
  if (s_AttachCounter <= 3 || !HasAnyInputDevice() || (s_AttachCounter % 15) == 0) {
    TryAttachInputDevices();
    (void)scePadSetProcessFocus();
  }

  // One fresh sample now, then publish everything the sampler thread accumulated
  // since the previous frame (edges are OR'd, so no press between frames is lost).
  SampleInputsLocked(true);
#if PS4LINUX_TV_REMOTE_INPUT
  UpdateTvRemoteHoldConfirm();
#endif
  m_FramePressed = m_ButtonsPressed;
  m_FrameReleased = m_ButtonsReleased;
  m_FrameCurrent = m_CurrentButtons;
  m_FrameHold = m_ButtonsHold;
  m_ButtonsPressed = 0;
  m_ButtonsReleased = 0;
  m_CurrentButtons = 0;
  m_ButtonsHold = 0;

  if (m_MenuConfirmLatchFrames > 0) {
    m_MenuConfirmLatchFrames--;
  }
  UnlockInput();
}
