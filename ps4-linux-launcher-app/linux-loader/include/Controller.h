// License: GPL-3.0

#ifndef CONTROLLER_H
#define CONTROLLER_H

#include <cstdint>

#include <orbis/_types/pad.h>
#include <orbis/_types/pthread.h>

#include "PadInputCommon.h"

// Home / PS: intercepted-only pulse or PlayStation bit (see PadInputCommon.h).
constexpr unsigned int PS4LINUX_TV_REMOTE_HOME_MASK =
    ORBIS_PAD_BUTTON_INTERCEPTED | ORBIS_PAD_BUTTON_PLAYSTATION;

// Bravia colored Options key → ORBIS_TRIANGLE (0x1000). Not Enter; must not open settings either.
constexpr unsigned int PS4LINUX_TV_REMOTE_OPTIONS_KEY_MASK = ORBIS_PAD_BUTTON_TRIANGLE;

// Center OK / face bits when the TV actually sends them (plus Right, remapped to Cross below).
constexpr unsigned int PS4LINUX_TV_REMOTE_OK_MASK =
    ORBIS_PAD_BUTTON_OPTIONS | ORBIS_PAD_BUTTON_CROSS | ORBIS_PAD_BUTTON_RIGHT |
    ORBIS_PAD_BUTTON_L3 | ORBIS_PAD_BUTTON_R3 | ORBIS_PAD_BUTTON_TOUCH_PAD;

// Menu Left on Bravia Sync remote → Circle (cancel/back). Menu Right → Cross (confirm).
constexpr unsigned int PS4LINUX_TV_REMOTE_CANCEL_MASK = ORBIS_PAD_BUTTON_LEFT;

constexpr unsigned int PS4LINUX_TV_REMOTE_DPAD_MASK =
    ORBIS_PAD_BUTTON_UP | ORBIS_PAD_BUTTON_DOWN;

class Controller {
public:
  Controller();
  ~Controller();

  void Update();

  unsigned int GetCurrentButtonsPressed();
  void SetCurrentButtonsPressed(unsigned int p_Buttons);
  unsigned int GetCurrentButtonsReleased();
  void SetCurrentButtonsReleased(unsigned int p_Buttons);

  bool GetButtonHold(unsigned int p_Filter);
  bool GetButtonPressed(unsigned int p_Filter);
  bool GetButtonReleased(unsigned int p_Filter);

  bool HasAnyInputDevice() const;
  /// DualShock / standard pad (not TV remote alone).
  bool HasDualShockPad() const { return m_PadId >= 0 || m_SystemStdPadId >= 0; }
  bool HasTvRemotePad() const { return m_TvRemotePadId >= 0; }
  bool HasUsbKeyboard() const { return m_KeyboardHandle >= 0; }
  unsigned int GetLastStandardRawButtons() const { return m_LastStandardButtons; }
  unsigned int GetLastTvRemoteRawButtons() const { return m_LastTvRemoteButtons; }

  /// Enter / OK: Cross or Circle per system setting; TV remote OK maps to the same (Home excluded).
  /// USB keyboard: Enter / Space / Numpad Enter.
  bool GetMenuConfirmPressed() const;
  void ConsumeMenuConfirm();

  /// Back / cancel: opposite face of system Enter. USB keyboard: Esc (always); Backspace/Delete
  /// outside text-entry mode.
  bool GetMenuBackPressed() const;

  /// When true, digit / numpad / Backspace feed TakeTextChar() instead of pad nav/cancel.
  void SetTextEntryMode(bool enabled);
  bool IsTextEntryMode() const { return m_TextEntryMode; }
  /// Edge-triggered: '0'..'9', '\b' (Backspace/Delete), or 0 if none this frame.
  char TakeTextChar();

private:
  void EnsureUserServiceReady();
  void TryAttachInputDevices();
  void TryAttachUsbKeyboard();
  void ReadKeyboardIntoState(bool setFocus);
  /// One poll of every input device; caller holds m_InputMtx.
  void SampleInputsLocked(bool setKeyboardFocus);
  void LockInput();
  void UnlockInput();
  void StartSampler();
  void StopSampler();
  static void *SamplerThreadMain(void *arg);
  void ApplyPadSample(unsigned int actual, unsigned int &lastButtons, bool isTvRemote);
  void MergePadRead(int handle, unsigned int &lastButtons, bool allowDisconnected, bool isTvRemote);
  void MergeStandardPadRead(int handle, unsigned int &lastButtons, OrbisPadData *outLatestState);
  unsigned int AdjustFaceButtonFilter(unsigned int filter) const;
  /// Map USB HID usage → logical pad bit (Enter→confirm face, Esc/Back→cancel face).
  unsigned int KeycodeToPadButton(uint16_t key) const;
  unsigned int MenuConfirmButton() const;
  unsigned int MenuBackButton() const;
  static unsigned int ButtonsWithStickAsDpad(const OrbisPadData &data);

  int m_UserId;
  int m_PadId;
  /// HDMI CEC OK often arrives on system-user standard port, not REMOTE_CONTROL dpad handle.
  int m_SystemStdPadId;
  int m_TvRemotePadId;
  bool m_TvRemotePadOwned;
  int m_KeyboardHandle;
  /// USB HID usage 0..255 — text-entry digit edge tracker only.
  bool m_KeyboardKeyDown[256];
  /// Pad bits currently held via USB keyboard (for rising-edge clicks only; no hold/repeat).
  unsigned int m_LastKeyboardPadButtons;
  bool m_TextEntryMode;
  char m_TextCharPressed;

  unsigned int m_LastStandardButtons;
  unsigned int m_LastSystemStdButtons;
  unsigned int m_LastTvRemoteButtons;

  /// Accumulators: every sample (sampler thread + Update) ORs edges in here.
  unsigned int m_ButtonsPressed;
  unsigned int m_ButtonsReleased;
  unsigned int m_CurrentButtons;
  unsigned int m_ButtonsHold;

  /// Per-frame snapshot published by Update(); all getters read these.
  /// Single press = one click: a tap shorter than one rendered frame is still caught
  /// because the sampler thread polls every input every ~8 ms between frames.
  unsigned int m_FramePressed;
  unsigned int m_FrameReleased;
  unsigned int m_FrameCurrent;
  unsigned int m_FrameHold;

  OrbisPthreadMutex m_InputMtx;
  bool m_InputMtxReady;
  OrbisPthread m_SamplerThread;
  volatile bool m_SamplerRun;
  bool m_SamplerStarted;
  bool m_LastTvHomeRaw;

  bool m_EnterIsCross;

  /// TV OK is often a single-frame edge; keep confirm alive for several frames.
  uint8_t m_MenuConfirmLatchFrames;

  void PulseMenuConfirm();
  void UpdateTvRemoteHoldConfirm();

  OrbisPadData m_PadData;
  uint16_t m_TvRemoteDownHoldFrames;
  bool m_TvRemoteDownConfirmFired;
};

#endif
