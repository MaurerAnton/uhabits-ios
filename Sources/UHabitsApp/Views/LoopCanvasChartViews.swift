// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI
import UHabitsCore

/// Native SwiftUI `Canvas` Ring visualization matching Loop's `RingView.kt`.
struct LoopRingCanvasView: View {
    let percentage: Double
    let color: Color
    let trackColor: Color
    let strokeWidth: Double
    let showLabel: Bool

    var body: some View {
        GeometryReader { geo in
            let model = RingViewModel(
                width: Double(geo.size.width),
                height: Double(geo.size.height),
                strokeWidth: strokeWidth,
                percentage: percentage,
                paletteIndex: 0
            )
            Canvas { context, _ in
                // Background track ring
                let trackRadius = model.midRadius
                let trackRect = CGRect(
                    x: model.centerX - trackRadius,
                    y: model.centerY - trackRadius,
                    width: trackRadius * 2,
                    height: trackRadius * 2
                )
                context.stroke(
                    Path(ellipseIn: trackRect),
                    with: .color(trackColor),
                    lineWidth: strokeWidth
                )

                // Progress annular sector
                let pts = model.annularSectorPoints(startFraction: 0.0, endFraction: percentage, steps: 48)
                if pts.count >= 4 {
                    var path = Path()
                    path.move(to: CGPoint(x: pts[0].x, y: pts[0].y))
                    for p in pts.dropFirst() {
                        path.addLine(to: CGPoint(x: p.x, y: p.y))
                    }
                    path.closeSubpath()
                    context.fill(path, with: .color(color))
                }

                if showLabel {
                    let pctText = Text("\(Int((model.percentage * 100.0).rounded()))%")
                        .font(.system(size: max(10, model.innerRadius * 0.65), weight: .bold, design: .rounded))
                        .foregroundColor(color)
                    context.draw(pctText, at: CGPoint(x: model.centerX, y: model.centerY))
                }
            }
        }
    }
}

/// Native Canvas Score Line Chart matching Loop's `ScoreChart.kt` with smooth area + polyline + axis grid.
struct LoopScoreChartCanvas: View {
    let scoresNewestFirst: [Score]
    let color: Color
    let gridColor: Color
    let labelColor: Color
    let backgroundFill: Color

    var body: some View {
        GeometryReader { geo in
            let w = Double(geo.size.width)
            let h = Double(geo.size.height)
            let layout = ScoreChartLayout.build(
                scoresNewestFirst: scoresNewestFirst,
                width: w,
                height: h,
                paddingLeft: 34.0,
                paddingRight: 10.0,
                paddingTop: 12.0,
                paddingBottom: 22.0
            )
            Canvas { context, _ in
                // Horizontal grid lines at 0%, 25%, 50%, 75%, 100%
                let safeH = max(1.0, h - 34.0)
                for step in 0...4 {
                    let frac = Double(step) / 4.0
                    let y = 12.0 + safeH * (1.0 - frac)
                    var line = Path()
                    line.move(to: CGPoint(x: 34.0, y: y))
                    line.addLine(to: CGPoint(x: w - 10.0, y: y))
                    context.stroke(line, with: .color(gridColor), lineWidth: 0.75)

                    let label = Text("\(step * 25)%")
                        .font(.system(size: 9))
                        .foregroundColor(labelColor)
                    context.draw(label, at: CGPoint(x: 30.0, y: y), anchor: .trailing)
                }

                guard layout.points.count >= 2 else {
                    if let p = layout.points.first {
                        let dot = CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)
                        context.fill(Path(ellipseIn: dot), with: .color(color))
                    }
                    return
                }

                // Filled area beneath curve
                var areaPath = Path()
                let baselineY = 12.0 + safeH
                areaPath.move(to: CGPoint(x: layout.points[0].x, y: baselineY))
                for p in layout.points {
                    areaPath.addLine(to: CGPoint(x: p.x, y: p.y))
                }
                areaPath.addLine(to: CGPoint(x: layout.points.last!.x, y: baselineY))
                areaPath.closeSubpath()
                context.fill(areaPath, with: .color(backgroundFill))

                // Stroke line
                var linePath = Path()
                linePath.move(to: CGPoint(x: layout.points[0].x, y: layout.points[0].y))
                for p in layout.points.dropFirst() {
                    linePath.addLine(to: CGPoint(x: p.x, y: p.y))
                }
                context.stroke(linePath, with: .color(color), style: StrokeStyle(lineWidth: 2.2, lineJoin: .round))

                // Draw endpoint marker
                if let last = layout.points.last {
                    let ring = CGRect(x: last.x - 4, y: last.y - 4, width: 8, height: 8)
                    context.fill(Path(ellipseIn: ring), with: .color(color))
                }

                // X axis date labels for oldest and newest
                let fmt = LocalDateFormatter()
                if let first = layout.points.first {
                    context.draw(
                        Text(fmt.shortMonthName(first.date)).font(.system(size: 9)).foregroundColor(labelColor),
                        at: CGPoint(x: first.x, y: h - 8.0),
                        anchor: .center
                    )
                }
                if let last = layout.points.last {
                    let lbl = layout.points.count > 2
                        ? "\(fmt.shortMonthName(last.date)) \(last.date.day)"
                        : "\(last.date.month)/\(last.date.day)"
                    context.draw(
                        Text(lbl).font(.system(size: 9)).foregroundColor(labelColor),
                        at: CGPoint(x: w - 12.0, y: h - 8.0),
                        anchor: .trailing
                    )
                }
            }
        }
    }
}

/// Native Canvas Bar Chart matching Loop's `BarChart.kt` bar widths, rounded caps, grid lines, and axis labels.
struct LoopBarChartCanvas: View {
    let entriesNewestFirst: [Entry]
    let isNumerical: Bool
    let color: Color
    let gridColor: Color
    let labelColor: Color

    var body: some View {
        GeometryReader { geo in
            let w = Double(geo.size.width)
            let h = Double(geo.size.height)
            let dataValues = entriesNewestFirst.prefix(24).reversed().map { max(0.0, Double($0.value) / 1000.0) }
            let layout = BarChartLayout.build(
                width: w,
                height: h,
                series: [dataValues],
                axisCount: dataValues.count,
                paddingTop: 20.0,
                footerHeight: 36.0,
                barGroupMargin: 4.0,
                barMargin: 2.5,
                barWidth: 12.0,
                nGridlines: 5
            )
            Canvas { context, _ in
                // Horizontal grid
                for line in layout.horizontalGridLines {
                    var p = Path()
                    p.move(to: CGPoint(x: 0, y: line.y))
                    p.addLine(to: CGPoint(x: w, y: line.y))
                    context.stroke(p, with: .color(gridColor), lineWidth: 0.7)
                }

                // Baseline
                let baseY = layout.paddingTop + layout.maxBarHeight
                var axis = Path()
                axis.move(to: CGPoint(x: 0, y: baseY))
                axis.addLine(to: CGPoint(x: w, y: baseY))
                context.stroke(axis, with: .color(gridColor), lineWidth: 1.0)

                // Bars with value annotations
                for bar in layout.bars {
                    let rect = CGRect(x: bar.x, y: bar.y, width: bar.width, height: bar.height)
                    let path = Path(roundedRect: rect, cornerRadius: min(3.0, bar.width * 0.2))
                    context.fill(path, with: .color(color))

                    let valLabel = NumericalCellFormatter.displayText(
                        rawValue: entriesForColumn(bar.dataColumn),
                        unit: "",
                        compact: true
                    )
                    if !valLabel.isEmpty {
                        context.draw(
                            Text(valLabel)
                                .font(.system(size: 8, weight: .semibold))
                                .foregroundColor(color),
                            at: CGPoint(x: bar.x + bar.width / 2.0, y: bar.y - 7.0),
                            anchor: .center
                        )
                    }
                }

                // Bottom date labels
                let chronological = Array(entriesNewestFirst.prefix(24).reversed())
                let fmt = LocalDateFormatter()
                for (idx, bar) in layout.bars.enumerated() {
                    if chronological.count > 12 && idx % 3 != 0 && idx != layout.bars.count - 1 { continue }
                    if bar.dataColumn < chronological.count {
                        let date = chronological[bar.dataColumn].date
                        let text = layout.nColumns <= 10
                            ? "\(fmt.shortMonthName(date)) \(date.day)"
                            : "\(date.month)/\(date.day)"
                        context.draw(
                            Text(text).font(.system(size: 8)).foregroundColor(labelColor),
                            at: CGPoint(x: bar.x + bar.width / 2.0, y: baseY + 12.0),
                            anchor: .center
                        )
                    }
                }
            }
        }
    }

    private func entriesForColumn(_ dataColumn: Int) -> Int {
        let chrono = Array(entriesNewestFirst.prefix(24).reversed())
        guard dataColumn >= 0 && dataColumn < chrono.count else { return 0 }
        return chrono[dataColumn].value
    }
}

/// Native Canvas horizontal bar chart for Best Streaks matching Loop's `StreakChart.kt`.
struct LoopStreakCanvasView: View {
    let streaks: [Streak]
    let color: Color
    let textColor: Color
    let labelColor: Color
    let gridColor: Color

    var body: some View {
        let layout = StreakChartLayout.build(streaks: Array(streaks.prefix(8)))
        let rowHeight: CGFloat = 30
        let totalHeight = max(64, CGFloat(max(1, layout.bars.count)) * rowHeight)

        return ScrollView(.horizontal, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(layout.bars.enumerated()), id: \.offset) { _, bar in
                    HStack(spacing: 8) {
                        Text("\(bar.streak.length)d")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundColor(textColor)
                            .frame(width: 38, alignment: .trailing)

                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 5)
                                    .fill(gridColor.opacity(0.4))
                                RoundedRectangle(cornerRadius: 5)
                                    .fill(color)
                                    .frame(width: max(8, geo.size.width * CGFloat(bar.normalizedLength)))
                            }
                        }
                        .frame(height: 18)

                        Text("\(bar.streak.start.toCSVString()) → \(bar.streak.end.toCSVString())")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(labelColor)
                            .frame(width: 170, alignment: .leading)
                    }
                    .frame(height: rowHeight)
                }
            }
            .frame(minHeight: totalHeight)
            .padding(.vertical, 4)
        }
    }
}
