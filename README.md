# Sama

A weather app for the iPhone (iOS 26 or later), in SwiftUI.

- The forecast of Google WeatherNext 3, ECMWF, GFS or ICON, by [Open-Meteo](https://open-meteo.com/) (CC BY 4.0). No key is needed.
- "Will it rain?" compares 4 sources hour by hour, and a notice can come before rain starts.
- A push to this branch builds the app on GitHub and takes its pictures in a simulator.

`Tests/main.swift` checks the data layer: `swiftc App/Model/Models.swift App/Model/OpenMeteo.swift Tests/main.swift -o t && ./t`
