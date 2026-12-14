import Charts
import SwiftUI

struct CategoriesDonut: View {
    var refreshTrigger = UUID()
    let insightStore: CategoriesInsightStore

    @State private var chartData: CategoriesInsight?
    @State private var isLoading = false
    @State private var loadFailed = false
    @State private var selectedAngle: Int?
    @State private var selectedCategory: CategoriesInsightElement?

    private var totalSpending: Double {
        chartData?.reduce(0) { $0 + abs($1.differenceFloat ?? 0) } ?? 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // The screen hosting this already states the period it covers
            Text("Spending")
                .font(.headline)

            if isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .frame(height: 320)
            } else if loadFailed, chartData == nil {
                ErrorStateView(message: "Couldn't load category summary.") {
                    Task { await loadChartData() }
                }
                .frame(height: 200)
            } else {
                Chart(chartData ?? [], id: \.id) { item in
                    SectorMark(
                        angle: .value("Amount", abs(item.differenceFloat ?? 0)),
                        innerRadius: .ratio(0.618),
                        outerRadius: selectedCategory?.id == item.id
                            ? .ratio(1.0)
                            : .ratio(0.9),
                        angularInset: 1.5
                    )
                    .cornerRadius(6)
                    .foregroundStyle(by: .value("Category", item.name ?? ""))
                    .opacity(selectedCategory == nil || selectedCategory?.id == item.id ? 1.0 : 0.4)
                }
                .chartAngleSelection(value: $selectedAngle)
                // Full width, so the legend wraps across the card instead of clipping
                .chartLegend(position: .bottom, alignment: .center, spacing: 16)
                // Centred on the plot area rather than the whole chart, which includes the legend
                .chartBackground { proxy in
                    GeometryReader { geometry in
                        if let plotFrame = proxy.plotFrame {
                            let frame = geometry[plotFrame]
                            centerAnnotation
                                .position(x: frame.midX, y: frame.midY)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 320)
            }
        }
        .onChange(of: selectedAngle) { _, newValue in
            withAnimation(.easeInOut(duration: 0.2)) {
                if let newValue {
                    selectedCategory = findCategory(for: newValue)
                } else {
                    selectedCategory = nil
                }
            }
        }
        .onChange(of: refreshTrigger) { _, _ in
            Task {
                await loadChartData()
            }
        }
        .onAppear {
            if chartData == nil {
                Task {
                    await loadChartData()
                }
            }
        }
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.2)) {
                selectedCategory = nil
                selectedAngle = nil
            }
        }
        .padding(CardStyle.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }

    /// The total, or the selected slice's name, amount and share, inside the ring.
    private var centerAnnotation: some View {
        VStack(spacing: 4) {
            if let selected = selectedCategory {
                Text(selected.name ?? "")
                    .font(.headline)
                    .lineLimit(1)
                Text(formatCurrency(
                    amount: selected.differenceFloat ?? 0,
                    code: selected.currencyCode ?? ""
                ))
                .font(.title3)
                .fontWeight(.bold)
                .foregroundStyle(.primary)
                Text(percentageOfTotal(amount: selected.differenceFloat ?? 0))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Total")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(formatCurrency(amount: totalSpending, code: chartData?.first?.currencyCode ?? ""))
                    .font(.title2)
                    .fontWeight(.bold)
            }
        }
        .frame(width: 120)
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.6)
    }

    private func findCategory(for angle: Int) -> CategoriesInsightElement? {
        let total = totalSpending
        guard total > 0 else { return nil }

        let normalizedValue = Double(angle) / 360.0 * total
        var cumulativeTotal: Double = 0

        for item in chartData ?? [] {
            let itemValue = abs(item.differenceFloat ?? 0)
            cumulativeTotal += itemValue
            if normalizedValue <= cumulativeTotal {
                return item
            }
        }
        return nil
    }

    private func formatCurrency(amount: Double, code: String) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = code
        formatter.maximumFractionDigits = 0
        return formatter.string(from: NSNumber(value: abs(amount))) ?? "\(abs(amount))"
    }

    private func percentageOfTotal(amount: Double) -> String {
        guard totalSpending > 0 else { return "0%" }
        let percentage = abs(amount) / totalSpending * 100
        return String(format: "%.1f%%", percentage)
    }

    private func loadChartData() async {
        let calendar = Calendar.current
        let now = Date()

        let startOfMonth = calendar.date(
            from: calendar.dateComponents([.year, .month], from: now)
        )!
        let endOfMonth = calendar.date(
            byAdding: DateComponents(month: 1, day: -1), to: startOfMonth
        )!

        isLoading = true
        loadFailed = false
        do {
            chartData = try await insightStore.insights(
                startDate: formatDateToYYYYMMDD(startOfMonth),
                endDate: formatDateToYYYYMMDD(endOfMonth)
            )
        } catch {
            loadFailed = true
            AppLog.networkError("Failed to load categories donut", error)
        }
        isLoading = false
    }
}
