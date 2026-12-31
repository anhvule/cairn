# Watch what Cairn sends (issue #20)

Logs every network call the Cairn process makes in the simulator while a UI test walks through capture, search and Ask. Results are in `notes/privacy-on-device.md`.

```bash
xcodebuild build-for-testing -project app/Cairn.xcodeproj -scheme Cairn \
  -destination 'platform=iOS Simulator,name=<simulator>' -derivedDataPath build/dd
playground/network-watch/run.sh <simulator>        # scripted model
playground/network-watch/run.sh <simulator> real   # Apple's model
```

The simulator must be booted. Each run starts with a control that fetches `https://example.com`; if the control logs nothing, the run proves nothing.

It sees only the app's own process. It can't be loaded into an app on a phone.
