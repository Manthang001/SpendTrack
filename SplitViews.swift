import SwiftUI
import SwiftData

// MARK: - Editing the friends' shares of a payment

/// One friend's share while the form is being edited (saved to SplitShare on Save).
struct DraftShare: Identifiable, Equatable {
    var id = UUID()
    var name: String = ""
    var amount: Double?
    var isSettled = false
    /// The saved SplitShare this came from, if any.
    var existingID: UUID?

    static func from(_ expense: Expense) -> [DraftShare] {
        expense.splits
            .sorted { $0.personName < $1.personName }
            .map { DraftShare(name: $0.personName, amount: $0.amount, isSettled: $0.isSettled, existingID: $0.uid) }
    }
}

enum SplitSync {
    /// Writes the edited shares back onto the payment: updates, adds and removes SplitShares.
    @MainActor
    static func apply(_ drafts: [DraftShare], to expense: Expense, context: ModelContext) {
        let valid = drafts.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty && ($0.amount ?? 0) > 0 }
        let keepIDs = Set(valid.compactMap(\.existingID))
        for share in expense.splits where !keepIDs.contains(share.uid) {
            context.delete(share)
        }
        for d in valid {
            let name = d.name.trimmingCharacters(in: .whitespaces)
            if let id = d.existingID, let share = expense.splits.first(where: { $0.uid == id }) {
                share.personName = name
                share.amount = d.amount ?? 0
            } else {
                let share = SplitShare(personName: name, amount: d.amount ?? 0)
                context.insert(share)
                share.expense = expense
            }
        }
    }
}

/// Form section: "Split with friends" — names, amounts, split equally, and your share.
struct SplitEditorSection: View {
    let total: Double
    @Binding var shares: [DraftShare]
    let knownPeople: [String]

    private var othersTotal: Double { shares.reduce(0) { $0 + ($1.amount ?? 0) } }
    private var myShare: Double { total - othersTotal }

    private var suggestions: [String] {
        let used = Set(shares.map { $0.name.lowercased() })
        return knownPeople.filter { !used.contains($0.lowercased()) }.prefix(8).map { $0 }
    }

    var body: some View {
        Section {
            ForEach($shares) { $share in
                HStack {
                    TextField("Friend's name", text: $share.name)
                        .textInputAutocapitalization(.words)
                        .disabled(share.isSettled)
                    Spacer()
                    Text("₹").foregroundStyle(.secondary)
                    TextField("0", value: $share.amount, format: .number)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 90)
                        .disabled(share.isSettled)
                    if share.isSettled {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.moneyIn)
                    }
                }
            }
            .onDelete { shares.remove(atOffsets: $0) }

            if !suggestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(suggestions, id: \.self) { name in
                            Button {
                                shares.append(DraftShare(name: name))
                            } label: {
                                Label(name, systemImage: "plus")
                                    .font(.caption)
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(Theme.tile, in: Capsule())
                                    .foregroundStyle(Color.primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            HStack {
                Button {
                    shares.append(DraftShare())
                } label: {
                    Label("Add person", systemImage: "person.badge.plus")
                }
                .buttonStyle(.borderless)
                Spacer()
                if !shares.isEmpty && total > 0 {
                    Button("Split equally") { splitEqually() }
                        .buttonStyle(.borderless)
                }
            }
        } header: {
            Text("Split with friends")
        } footer: {
            if !shares.isEmpty {
                if myShare < -0.005 {
                    Text("Friends' shares add up to more than the payment.").foregroundStyle(Theme.warning)
                } else {
                    Text("Your share: \(max(0, myShare).inr). Only your share counts as your spending; the rest shows under “Friends owe you”.")
                }
            } else {
                Text("Paid for friends too? Add them here so only your share counts as spending.")
            }
        }
    }

    /// Everyone (including you) pays the same. Already-settled shares are left alone.
    private func splitEqually() {
        let people = Double(shares.count + 1)
        let each = (total / people * 100).rounded() / 100
        for i in shares.indices where !shares[i].isSettled {
            shares[i].amount = each
        }
    }
}

// MARK: - "This money is a friend paying me back"

struct RepaymentPicker: View {
    let credit: Expense
    let openShares: [SplitShare]
    @Binding var selected: Set<UUID>

    private var selectedTotal: Double {
        openShares.filter { selected.contains($0.uid) }.reduce(0) { $0 + $1.amount }
    }

    var body: some View {
        Section {
            if openShares.isEmpty {
                Text("Nobody owes you anything right now. Split a payment first, then mark it paid back here.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            ForEach(openShares) { share in
                Button {
                    if selected.contains(share.uid) { selected.remove(share.uid) } else { selected.insert(share.uid) }
                } label: {
                    HStack {
                        Image(systemName: selected.contains(share.uid) ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selected.contains(share.uid) ? Theme.accent : Theme.secondaryText)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(share.personName).foregroundStyle(.primary)
                            if let e = share.expense {
                                Text("\(e.displayPayee) · \(e.date.formatted(.dateTime.day().month(.abbreviated)))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Text(share.amount.inr).monospacedDigit().foregroundStyle(.primary)
                    }
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text("Which split is this paying back?")
        } footer: {
            if !selected.isEmpty {
                let diff = credit.amount - selectedTotal
                if abs(diff) < 0.5 {
                    Text("Matches exactly.")
                } else if diff > 0 {
                    Text("Selected \(selectedTotal.inr) of \(credit.amount.inr) received. The extra \(diff.inr) isn't counted as income.")
                } else {
                    Text("Selected \(selectedTotal.inr), but only \(credit.amount.inr) was received. Those shares will still be marked as paid.")
                }
            }
        }
    }
}

// MARK: - Who owes you

struct SplitsView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<SplitShare> { !$0.isSettled }) private var open: [SplitShare]
    @Query(filter: #Predicate<SplitShare> { $0.isSettled }) private var settled: [SplitShare]

    private struct PersonGroup: Identifiable {
        let name: String
        let shares: [SplitShare]
        var id: String { name.lowercased() }
        var total: Double { shares.reduce(0) { $0 + $1.amount } }
    }

    private var groups: [PersonGroup] {
        let byPerson = Dictionary(grouping: open) { (share: SplitShare) -> String in
            share.personName.trimmingCharacters(in: .whitespaces).lowercased()
        }
        var result: [PersonGroup] = []
        for (key, shares) in byPerson {
            let sorted = shares.sorted { a, b in (a.expense?.date ?? .distantPast) > (b.expense?.date ?? .distantPast) }
            result.append(PersonGroup(name: shares.first?.personName ?? key, shares: sorted))
        }
        return result.sorted { $0.total > $1.total }
    }

    /// Shares waiting for the "Cash or UPI?" answer.
    private struct PayBack: Identifiable {
        let id = UUID()
        let shares: [SplitShare]
        let title: String
    }
    @State private var payBack: PayBack?

    private var recentSettled: [SplitShare] {
        Array(settled.sorted { ($0.settledAt ?? .distantPast) > ($1.settledAt ?? .distantPast) }.prefix(30))
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Friends owe you").font(.caption).foregroundStyle(.secondary)
                    Text(open.reduce(0) { $0 + $1.amount }.inr)
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                }
            } footer: {
                Text("When a friend pays you back by UPI, the “money received” SMS lets you pick which split it settles. Otherwise, swipe a row or tap “Paid back” and choose Cash or UPI.")
            }

            if groups.isEmpty {
                ContentUnavailableView("All settled", systemImage: "checkmark.seal",
                                       description: Text("Split a payment from its edit screen to track what friends owe you."))
            }

            ForEach(groups) { group in
                Section {
                    ForEach(group.shares) { share in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(share.expense?.displayPayee ?? "Payment")
                                if let e = share.expense {
                                    Text("\(e.date.formatted(.dateTime.day().month(.abbreviated))) · total \(e.amount.inr)")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Text(share.amount.inr).monospacedDigit()
                        }
                        .swipeActions {
                            Button("Paid back") {
                                payBack = PayBack(shares: [share],
                                                  title: "How did \(share.personName) pay back \(share.amount.inr)?")
                            }
                            .tint(.green)
                        }
                    }
                    Button {
                        payBack = PayBack(shares: group.shares,
                                          title: "How did \(group.name) pay back \(group.total.inr)?")
                    } label: {
                        Label("Paid back (all \(group.total.inr))", systemImage: "checkmark.circle")
                    }
                } header: {
                    HStack {
                        Text(group.name).font(.headline).foregroundStyle(.primary).textCase(nil)
                        Spacer()
                        Text(group.total.inr).font(.headline.monospacedDigit()).foregroundStyle(.primary)
                    }
                }
            }

            if !recentSettled.isEmpty {
                Section("Paid back") {
                    ForEach(recentSettled) { share in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(share.personName)
                                Text("\(share.expense?.displayPayee ?? "Payment") · \(share.settledVia ?? (share.settlement == nil ? "Cash" : "UPI"))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(share.amount.inr).monospacedDigit().foregroundStyle(.secondary)
                        }
                        .swipeActions {
                            Button("Undo") { ExpenseService.unsettle(share, context: context) }
                        }
                    }
                }
            }
        }
        .navigationTitle("Splits")
        .confirmationDialog(payBack?.title ?? "Paid back",
                            isPresented: Binding(get: { payBack != nil }, set: { if !$0 { payBack = nil } }),
                            titleVisibility: .visible,
                            presenting: payBack) { request in
            Button("Cash") { ExpenseService.settleManually(request.shares, via: "Cash", context: context) }
            Button("UPI") { ExpenseService.settleManually(request.shares, via: "UPI", context: context) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("If the UPI money is already logged as “Money received”, you can instead open it from Home and link it to this split.")
        }
    }
}
