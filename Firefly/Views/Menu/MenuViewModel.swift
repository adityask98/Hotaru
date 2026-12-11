import Foundation

@MainActor
@Observable
final class MenuViewModel {
    var transactionSheetShown = false
    var transactionAddSheetShown = false // New transaction add page

    func openTransactionSheet() {
        transactionSheetShown = true
    }

    func openTransactionAddSheet() {
        transactionAddSheetShown = true
    }
}
