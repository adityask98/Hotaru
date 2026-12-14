import SwiftUI

struct BudgetsView: View {
    var body: some View {
        ScrollView {
            VStack {}
        }
        .navigationTitle("Budgets")
        .toolbar {
            ToolbarOverflowMenu {
                WebviewButton(url: WebviewPaths.budgets())
            }
        }
    }
}

// #Preview {
//    BudgetsView()
// }
