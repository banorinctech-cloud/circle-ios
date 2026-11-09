import SwiftData
import SwiftUI

struct CostSplitView: View {
    let event: Event

    @Query private var expenses: [Expense]
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var supabase: SupabaseService
    @AppStorage("circle.displayName") private var displayName = "You"
    @State private var showingAdd = false
    @State private var expenseSubscription: SupabaseRealtime.Subscription?

    private var participants: [String] {
        CostSplitCalculator.participants(for: event, myName: displayName)
    }

    private var balances: [CostSplitCalculator.Balance] {
        CostSplitCalculator.balances(expenses: expenses, participants: participants)
    }

    init(event: Event) {
        self.event = event
        let eventID = event.id
        _expenses = Query(
            filter: #Predicate<Expense> { $0.event?.id == eventID },
            sort: \Expense.paidAt,
            order: .reverse
        )
    }

    var body: some View {
        List {
            Section {
                HStack {
                    Text("Total spent")
                    Spacer()
                    Text(CostSplitCalculator.total(expenses), format: .currency(code: "USD"))
                        .font(.headline)
                }
                HStack {
                    Text("Split between \(participants.count)")
                    Spacer()
                    Text("$\(perPerson, specifier: "%.2f") each")
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline)
            }

            Section("Balances") {
                if balances.isEmpty {
                    Text("Add an expense to start splitting.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(balances) { balance in
                        HStack {
                            AvatarView(name: balance.name, colorHex: "#2B6BA3", size: 32)
                            VStack(alignment: .leading) {
                                Text(balance.name)
                                Text("paid \(balance.paid, format: .currency(code: "USD"))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(balance.balance, format: .currency(code: "USD"))
                                .font(.headline)
                                .foregroundStyle(balance.balance >= 0 ? .green : .orange)
                        }
                    }
                    Text("Green = gets money back · Orange = owes")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Expenses") {
                if expenses.isEmpty {
                    Text("No expenses yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(expenses) { expense in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(expense.title)
                                Text("Paid by \(expense.paidBy)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(expense.amount, format: .currency(code: "USD"))
                                .font(.headline)
                        }
                        // expenses_delete requires can_manage_event (event
                        // creator or an invited circle's owner). Offering
                        // the swipe to anyone else would delete locally
                        // and resurrect on the next pull.
                        .swipeActions {
                            if supabase.canManageEvent(event) {
                                Button("Delete", role: .destructive) {
                                    Task { await supabase.deleteExpense(expense) }
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Split Costs")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showingAdd = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showingAdd) {
            NavigationStack {
                AddExpenseView(event: event)
            }
        }
        .task {
            await supabase.pullExpenses(eventId: event.id)
            expenseSubscription = await supabase.subscribeExpenses(eventId: event.id)
        }
        .onDisappear {
            if let sub = expenseSubscription {
                Task { await supabase.unsubscribe(sub) }
                expenseSubscription = nil
            }
        }
    }

    private var perPerson: Double {
        guard !participants.isEmpty else { return 0 }
        return CostSplitCalculator.total(expenses) / Double(participants.count)
    }
}

private struct AddExpenseView: View {
    let event: Event
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var supabase: SupabaseService
    @Environment(\.dismiss) private var dismiss
    @AppStorage("circle.displayName") private var displayName = "You"

    @State private var title = ""
    @State private var amount = 0.0
    @State private var paidBy = ""

    var body: some View {
        Form {
            TextField("What was it for?", text: $title)
            TextField("Amount", value: $amount, format: .currency(code: "USD"))
                .keyboardType(.decimalPad)
            TextField("Paid by", text: $paidBy)
        }
        .navigationTitle("Add Expense")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { paidBy = displayName }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || amount <= 0)
            }
        }
    }

    private func save() {
        let expense = Expense(
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            amount: amount,
            paidBy: paidBy.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? displayName : paidBy,
            event: event
        )
        modelContext.insert(expense)
        event.expenses.append(expense)
        try? modelContext.save()
        Task { await supabase.pushExpense(expense) }
        dismiss()
    }
}
