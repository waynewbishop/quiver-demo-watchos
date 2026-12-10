// Copyright 2026 Wayne W Bishop. All rights reserved.
//
//
// Licensed under the Apache License, Version 2.0 (the "License"); you may not use this
// file except in compliance with the License. You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software distributed under
// the License is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF
// ANY KIND, either express or implied. See the License for the specific language governing
// permissions and limitations under the License.

import SwiftUI

/// A faint filled elevation profile of the run so far, drawn behind the Pace page like the history strip
/// along the bottom of a Zwift screen. No numbers: it only shows the climbs building.
struct ElevationProfile: View {
    let altitudes: [Double]

    var body: some View {
        if altitudes.count >= 2 {
            ZStack {
                ProfileShape(altitudes: altitudes, closed: true)
                    .fill(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.04)],
                                         startPoint: .top, endPoint: .bottom))
                ProfileShape(altitudes: altitudes, closed: false)
                    .stroke(.white.opacity(0.35), lineWidth: 1.5)
            }
            .accessibilityHidden(true)
            .allowsHitTesting(false)
        }
    }
}

private struct ProfileShape: Shape {
    let altitudes: [Double]
    let closed: Bool

    func path(in rect: CGRect) -> Path {
        guard let low = altitudes.min(), let high = altitudes.max(), altitudes.count >= 2 else { return Path() }
        // At least 20 m of range, so a flat run reads as flat instead of every metre looking like a hill.
        let span = max(high - low, 20)
        let step = rect.width / CGFloat(altitudes.count - 1)
        let y = { (altitude: Double) in rect.maxY - CGFloat((altitude - low) / span) * rect.height * 0.9 }
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: y(altitudes[0])))
        for (index, altitude) in altitudes.enumerated().dropFirst() {
            path.addLine(to: CGPoint(x: rect.minX + CGFloat(index) * step, y: y(altitude)))
        }
        if closed {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}
