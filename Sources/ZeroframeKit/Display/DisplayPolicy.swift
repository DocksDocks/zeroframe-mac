/// Everything that decides if the built-in display is on or off.
struct DisplayState: Equatable, Sendable {
  /// False when macOS reports no built-in display, for example with a closed lid.
  var builtInIsAttached = true
  var builtInIsOn = true
  /// A real external display shows a picture.
  var externalIsOn = false
  /// A real external display is there, but it can sleep.
  var externalIsConnected = false
  var displaysSleep = false
  /// Nil on a Mac without a lid.
  var lidIsClosed: Bool?
  /// False behind the lock screen and after a switch to another user.
  var sessionIsActive = true
}

enum DisplayAction: Equatable, Sendable {
  case turnBuiltInOn
  case turnBuiltInOff
}

enum DisplayPolicy {
  /// macOS refuses to turn the built-in display on again when no other display
  /// shows a picture. So the display must come back while one still does, and
  /// before a moment in which this app cannot act. `docs/display.md` holds the
  /// measurements.
  static func action(for state: DisplayState, turnsOffBuiltIn: Bool) -> DisplayAction? {
    guard state.builtInIsAttached else { return nil }
    if state.builtInIsOn {
      let mayTurnOff =
        turnsOffBuiltIn && state.externalIsOn && state.sessionIsActive && !state.displaysSleep
        && state.lidIsClosed == false
      return mayTurnOff ? .turnBuiltInOff : nil
    }
    // These two are safety rules, so they ignore the setting and the sleep state.
    if !state.externalIsConnected || !state.sessionIsActive { return .turnBuiltInOn }
    // A change while the lid is closed also changes the external display.
    if !turnsOffBuiltIn && !state.displaysSleep && state.lidIsClosed != true {
      return .turnBuiltInOn
    }
    return nil
  }
}
