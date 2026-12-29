# Watch Workout Pro

Create, import, share, and schedule structured workouts on iPhone. Apple’s Workout app runs and records the sessions on your paired Apple Watch.

[App Store](https://apps.apple.com/app/id6822902745) · [Support](https://pulshealth.com/watch-workout-pro/support/) · [Privacy](https://pulshealth.com/watch-workout-pro/privacy/)

## Free and Pro

The App Store app is free to download. The free allowance is a lifetime total of 5 workouts, all of which can use AI, and 2 scheduled sessions. Editing and sharing saved workouts stays free.

Pro removes those limits and adds weekly repeats. In the US it costs $1.99 a month or $19.99 once for Lifetime.

## Build the iPhone app

Open `WatchWorkoutPro.xcodeproj` in Xcode and run the WatchWorkoutPro scheme on an iOS 18 or later simulator. Use a current Xcode with the iOS 27 SDK to compile the source. To regenerate the project, install XcodeGen and run `xcodegen generate`. For a device build, supply your own signing team in the ignored `Configuration/Local.xcconfig` and configure identifiers, iCloud, and associated domains for your account.

Run `./scripts/test.sh` with an installed simulator destination as its first argument. WorkoutKit delivery requires a physical paired watch. On-device AI requires compatible hardware and system model availability.

## Connector and workout formats

The Node.js service implements the OAuth/MCP connector and browser-readable workout shares. Use Node.js 24 or later and run `npm ci` and `npm test` from `server/`. The catalog and browser studio sources are in `catalog/`. See the [workout format](docs/workout-format.md) and [example workouts](examples/).

## License

[Apache License 2.0](LICENSE). Third-party dependencies and Apple platform components retain their respective licenses.

See the [trademark policy](TRADEMARK.md) when distributing a fork.
