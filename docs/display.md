# How Zeroframe Display keeps a picture

Zeroframe disconnects the built-in display in software. macOS then acts as if the display is absent.
These measurements on a MacBook Pro with macOS 26.5 decide the rules in `DisplayPolicy.swift`.

## What macOS does

| Measurement | Consequence |
| --- | --- |
| macOS refuses to turn the built-in display on while no other display shows a picture. The call reports success, but the display stays black. | The display must come back while another one still shows a picture. |
| Without the built-in display, macOS does not always report that the external one was unplugged. | A check runs every 15 seconds while the built-in display is off. It cannot repair every case. |
| The display stays off after the app ends or crashes, also when the app asked for a change "for the app only". | The app turns the display on before it ends. After a crash, macOS starts the app again if the app started at login. |
| macOS remembers one mode for each combination of displays. A display fell from 240 Hz to 144 Hz when the built-in one went off. | The app notes the mode of every display before a change, and sets it again after the change. |
| After a restart with an external display, the built-in display stays off until login. | The external display shows the sign-in screen. The app acts after login. |
| After a start without an external display, the built-in display works. | This is the way out when nothing else works. |
| macOS refuses changes for a moment while the lock screen appears. | The app tries again after two seconds. |
| macOS can list an empty display (vendor 0, model 0). | An empty display never counts as an external display. |
| A change while the lid is closed also changes the external display. | With a closed lid, the app does not turn the built-in display off or on for a setting. |

## Rules

Zeroframe turns the built-in display off only if all of these are true:

- the user selected it
- a real external display shows a picture
- the lid is open
- the user is logged in, and the screen is not locked
- the displays do not sleep
- macOS reports sleep to the app

It turns the built-in display on before sleep, a screen lock, a change of the user, a power off, and the
end of the app. It never turns the last display off. A damaged settings file turns nothing off.

One gap stays: if the external display disappears while the lid is closed, the built-in display can
stay black when the lid opens. Connect the external display again.

## If the screen is black

1. Connect the external display again.
2. If that does not help, unplug every external display, and hold the power button until the Mac turns
   off. Then turn it on.

With another computer and Remote Login, you can also run this command. It works only while another
display shows a picture:

```sh
/Applications/Zeroframe.app/Contents/Helpers/zeroframe display on
```

## Start at login

The app writes `~/Library/LaunchAgents/com.docksdocks.zeroframe-mac.display.plist` when you turn Zeroframe
Display on, and moves the file to the Trash when you turn it off.

The newer interface of macOS (`SMAppService`) does not work here. It binds the start to one exact build
when the app has no developer certificate. After an update, macOS refused to start the app with "Launch
Constraint Violation". A new registration, a pause of 10 seconds, and a stable signature rule did not help.

## Resolutions

- The app sets a mode only for the time in which it runs. macOS restores its own mode when the app ends.
- Zeroframe sets a mode by itself only after the user selected **Keep** for it once.
- The gaming list shows modes with the shape of the display and fewer pixels. Each size has the best
  refresh rate that the display offers for it.

## Logs

```sh
log show --predicate 'subsystem == "com.docksdocks.zeroframe-mac"' --last 1h
```
