import SwiftUI

/// Accent used for filter UI (the app has no AccentColor set). Dark text on
/// this fill is high-contrast; don't use it as text/icon colour on light grey.
let filterAccent = Color(red: 1.0, green: 0.616, blue: 0.361) // #FF9D5C
let filterAccentText = Color(red: 0.169, green: 0.078, blue: 0) // #2B1400

/// Filter editor presented as a sheet. It edits a *draft* copy of the filter;
/// nothing reaches the view model until the user taps Apply, and dismissing
/// the sheet discards the draft.
struct TransactionsFilterSheet: View {
    let onApply: (_ start: Date, _ end: Date, _ type: TransactionTypes) -> Void

    @State private var start: Date
    @State private var end: Date
    @State private var type: TransactionTypes
    @Environment(\.dismiss) private var dismiss

    init(
        start: Date,
        end: Date,
        type: TransactionTypes,
        onApply: @escaping (_ start: Date, _ end: Date, _ type: TransactionTypes) -> Void
    ) {
        _start = State(initialValue: start)
        _end = State(initialValue: end)
        _type = State(initialValue: type)
        self.onApply = onApply
    }

    private var isInvalidRange: Bool {
        start > end
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Type") {
                    Picker("Type", selection: $type) {
                        ForEach(TransactionTypes.filterCases) { type in
                            Text(type.displayName).tag(type)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }

                Section {
                    DatePicker("Start", selection: $start, in: ...end, displayedComponents: .date)
                    DatePicker("End", selection: $end, in: start..., displayedComponents: .date)
                } header: {
                    Text("Date Range")
                } footer: {
                    Text("Defaults to the last month.")
                }
            }
            .tint(filterAccent)
            .navigationTitle("Filter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Reset") {
                        start = TransactionsViewModel.defaultStartDate
                        end = Date.now
                        type = .all
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        onApply(start, end, type)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(isInvalidRange)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

/// Active filters as removable chips. Lives at the top of the list's scroll
/// content (scrolls away) and renders nothing when no filter is active.
struct TransactionsFilterChips: View {
    @ObservedObject var transactions: TransactionsViewModel
    let onChange: () -> Void

    var body: some View {
        if transactions.hasActiveFilters {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if transactions.type != .all {
                        chip(transactions.type.displayName, label: "type") {
                            transactions.type = .all
                            onChange()
                        }
                    }
                    if transactions.isDateRangeCustom {
                        chip(
                            formatDateRange(transactions.startDate, transactions.endDate),
                            label: "date range"
                        ) {
                            transactions.resetDateRange()
                            onChange()
                        }
                    }
                }
                .padding(.horizontal)
            }
            .padding(.bottom, 4)
        }
    }

    private func chip(_ text: String, label: String, clear: @escaping () -> Void) -> some View {
        Button(action: clear) {
            HStack(spacing: 6) {
                Text(text)
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
            }
            .font(.footnote.weight(.semibold))
            .fontDesign(.rounded)
            .foregroundStyle(filterAccentText)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(filterAccent, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(text)
        .accessibilityHint("Clears \(label) filter")
    }
}
