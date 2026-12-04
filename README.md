# True Effort Score Demo

The TES demo records outdoor and indoor runs with HealthKit and calculates True Effort Score using Quiver 1.6.0. The workout shows pace, time, distance, heart rate, manual splits, and effort when the required sensors are available. The summary shows the finalized score, time in each effort category, and heart rate relative to the personal baseline when available.

## Run on a watch

Open `quiver-demo-watchos.xcodeproj`, select the **TESDemoWatch** scheme, and choose a physical Apple Watch running watchOS 26.2 or later. Set your signing team for the container, watch app, and widget extension. Enable the App Group listed in the watch app and widget entitlements for both bundle IDs. Grant access to Health, Motion, and Location when prompted. Location enables outdoor grade and route capture. The project can also be built for the simulator to check the UI, but live running sensors require hardware.

The app saves the workout to Health even when it lacks enough sensor data for TES. TES requires at least 60 seconds of scored active time. The summary reports sensor coverage so partial scores can be interpreted accordingly. It derives outdoor grade over a roughly 35-meter window and uses Quiver’s fixed 0.5% indoor grade. Both live sensor delivery and the coverage and grade thresholds need field testing.

The TES demo keeps the most recent summary and the Quiver baseline on the watch. The former simulated demo remains in the repository for reference and is excluded from the watch target.


## Watch face and Smart Stack

**Start Run** opens the TES demo’s workout picker from a circular slot. **Last Run** shows completed distance and, when available, True Effort Score in a rectangular slot or the Smart Stack. Tap it to open the full watch summary. The complications update after a run is saved or distance units change. **This Week** shows HealthKit running distance in a corner slot. It refreshes when the TES demo opens or saves a run and resets at the next local calendar week.


## Review runs on iPhone

Run the **TESDemo** scheme to open the TES demo and connect to Health. Today shows the latest run and this week’s mileage, elevation gain, and available TES. Runs lists available HealthKit running workouts, and Trends shows eight weeks of mileage, elevation gain when recorded, and TES with the number of scored runs in each total. A run detail includes its source, elapsed duration, distance, average pace, and the route and measurements HealthKit makes available. Scrubbing a chart aligns the cursor across the charts and route.

For workouts recorded in the TES demo with enough sensor coverage, Apple Watch queues the TES result and timeline for transfer to its paired iPhone. In the run detail, scrub the effort and recorded-versus-expected heart-rate charts alongside the route. HealthKit workouts without matching TES data remain available with their recorded metrics.

Imported workouts can show an estimated TES when HealthKit has enough overlapping heart rate, running speed, stride length, vertical oscillation, and (outdoors) route data. The TES demo estimates cadence from speed and step length and uses Quiver’s bundled classifier. Imports do not update the Watch baseline. If you previously granted access, use **Connect to Health** again to allow the additional running measurements.

To compare repeat runs, use **Compare with Earlier Run** in the run detail. The overlaid routes help confirm the course, and the comparison shows pace, time, heart rate, and available TES for both runs.

On Watch, **Run Settings** lets you choose the primary pace metric and configure timed work and recovery repeats. After saving a workout, you can optionally record session RPE on a 1–10 scale. The rating stays on Watch with the most recent run and does not affect TES.

Run the replay and grade tests with Product → Test in the **TESDemoWatch** scheme on a Watch simulator.

Use **Share CSV** in the Watch run summary to share TES inputs and optional session RPE. The export includes timestamps and altitude, which can suggest a route, and excludes GPS coordinates.
