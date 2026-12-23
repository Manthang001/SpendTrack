import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Expense.date) private var expenses: [Expense]
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]
    @State private var exportURL: URL?
    @State private var widgetStatus = WidgetSnapshot.status

    var body: some View {
        NavigationStack {
            List {
                Section("Automatic UPI capture") {
                    NavigationLink { AutomationGuideView() } label: {
                        Label("Set up Shortcuts automation", systemImage: "wand.and.stars")
                    }
                    NavigationLink { SMSTesterView() } label: {
                        Label("Test with a bank SMS", systemImage: "text.bubble")
                    }
                }

                Section {
                    NavigationLink { AccountsView() } label: {
                        Label("Bank accounts & UPI IDs", systemImage: "building.columns")
                    }
                    NavigationLink { CategoriesView() } label: {
                        Label("Categories", systemImage: "square.grid.2x2")
                    }
                    NavigationLink { PayeeRulesView() } label: {
                        Label("Saved payees", systemImage: "person.crop.circle.badge.checkmark")
                    }
                }

                Section {
                    Button {
                        WidgetSync.update(context: context)
                        widgetStatus = WidgetSnapshot.status
                    } label: {
                        Label("Refresh widget now", systemImage: "arrow.clockwise")
                    }
                    Text(widgetStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                } header: {
                    Text("Widget")
                } footer: {
                    Text("If this says “No shared folder”, take a screenshot of it and send it to Claude.")
                }

                Section("Data") {
                    Button {
                        let url = FileManager.default.temporaryDirectory.appendingPathComponent("SpendTrack.csv")
                        try? ExpenseService.csv(expenses, categories: categories).write(to: url, atomically: true, encoding: .utf8)
                        exportURL = url
                    } label: {
                        Label("Prepare CSV export (\(expenses.count) payments)", systemImage: "square.and.arrow.up")
                    }
                    if let exportURL {
                        ShareLink(item: exportURL) { Label("Share SpendTrack.csv", systemImage: "doc.text") }
                    }
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Accounts with multiple UPI IDs

struct AccountsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \BankAccount.name) private var accounts: [BankAccount]
    @State private var editing: BankAccount?
    @State private var addNew = false

    var body: some View {
        List {
            Section {
                ForEach(accounts) { acc in
                    Button { editing = acc } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(acc.name)  ••\(acc.last4)").font(.headline).foregroundStyle(.primary)
                            ForEach(acc.upiIDs, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
                .onDelete { idx in
                    for i in idx { context.delete(accounts[i]) }
                    try? context.save()
                }
            } footer: {
                Text("Add every UPI ID linked to an account (GPay, PhonePe, Paytm, BHIM…). SpendTrack uses them to tell which account paid and so it never mistakes your own UPI ID for the payee. Payments from all your UPI IDs land in the same account.")
            }
        }
        .navigationTitle("Accounts")
        .toolbar { Button { addNew = true } label: { Image(systemName: "plus") } }
        .sheet(item: $editing) { AccountEditor(account: $0) }
        .sheet(isPresented: $addNew) { AccountEditor(account: nil) }
    }
}

struct AccountEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let account: BankAccount?

    @State private var name = ""
    @State private var last4 = ""
    @State private var ids: [String] = []
    @State private var newID = ""
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Account") {
                    TextField("Bank name (e.g. HDFC Savings)", text: $name)
                    TextField("Last 4 digits of account no.", text: $last4)
                        .keyboardType(.numberPad)
                }
                Section("UPI IDs on this account") {
                    ForEach(ids, id: \.self) { Text($0) }
                        .onDelete { ids.remove(atOffsets: $0) }
                    HStack {
                        TextField("name@okhdfcbank", text: $newID)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.emailAddress)
                        Button("Add") {
                            let v = newID.trimmingCharacters(in: .whitespaces).lowercased()
                            if v.contains("@") && !ids.contains(v) { ids.append(v) }
                            newID = ""
                        }
                        .disabled(!newID.contains("@"))
                    }
                }
            }
            .navigationTitle(account == nil ? "New Account" : "Edit Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let a = account ?? {
                            let n = BankAccount(name: name, last4: last4)
                            context.insert(n)
                            return n
                        }()
                        a.name = name
                        a.last4 = last4.trimmingCharacters(in: .whitespaces)
                        let pendingID = newID.trimmingCharacters(in: .whitespaces).lowercased()
                        if pendingID.contains("@") && !ids.contains(pendingID) { ids.append(pendingID) }
                        a.upiIDs = ids
                        try? context.save()
                        dismiss()
                    }
                    .disabled(name.isEmpty)
                }
            }
            .onAppear {
                guard !loaded, let a = account else { return }
                loaded = true
                name = a.name; last4 = a.last4; ids = a.upiIDs
            }
        }
    }
}

// MARK: - Categories

private struct NewCategoryTarget: Identifiable {
    let parent: String?
    var isIncome = false
    var id: String { isIncome ? "__income__" : (parent ?? "__broad__") }
}

struct CategoriesView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]
    @State private var addUnder: NewCategoryTarget?

    var body: some View {
        List {
            ForEach(categories.spending.broad) { parent in
                Section {
                    ForEach(categories.children(of: parent.name)) { sub in
                        HStack(spacing: 12) {
                            CategoryIcon(category: sub, size: 26)
                            Text(sub.name)
                        }
                        .swipeActions {
                            Button("Delete", role: .destructive) { delete(sub) }
                        }
                    }
                    Button {
                        addUnder = NewCategoryTarget(parent: parent.name)
                    } label: {
                        Label("Add sub-category", systemImage: "plus").font(.subheadline)
                    }
                } header: {
                    HStack(spacing: 8) {
                        CategoryIcon(category: parent, size: 24)
                        Text(parent.name).font(.headline).foregroundStyle(.primary).textCase(nil)
                        Spacer()
                        Menu {
                            Button("Delete \(parent.name) and its sub-categories", role: .destructive) { delete(parent) }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                }
            }

            Section {
                ForEach(categories.incomeOnly) { cat in
                    HStack(spacing: 12) {
                        CategoryIcon(category: cat, size: 26)
                        Text(cat.name)
                    }
                    .swipeActions {
                        Button("Delete", role: .destructive) { delete(cat) }
                    }
                }
                Button {
                    addUnder = NewCategoryTarget(parent: nil, isIncome: true)
                } label: {
                    Label("Add income category", systemImage: "plus").font(.subheadline)
                }
            } header: {
                Text("Money received").font(.headline).foregroundStyle(.primary).textCase(nil)
            }
        }
        .navigationTitle("Categories")
        .toolbar {
            Button { addUnder = NewCategoryTarget(parent: nil) } label: { Label("New broad category", systemImage: "plus") }
        }
        .sheet(item: $addUnder) { target in
            NewCategoryView(parentName: target.parent, isIncome: target.isIncome,
                            nextOrder: (categories.map(\.sortOrder).max() ?? 0) + 1)
        }
    }

    private func delete(_ cat: SpendCategory) {
        // Past payments keep their category name; they just won't have an icon.
        for sub in categories.children(of: cat.name) { context.delete(sub) }
        context.delete(cat)
        try? context.save()
    }
}

struct NewCategoryView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]
    let parentName: String?
    var isIncome = false
    let nextOrder: Int

    @State private var name = ""
    @State private var icon = "tag"
    @State private var colorHex = "#007AFF"

    private let icons = ["tag", "fork.knife", "cup.and.saucer", "cart", "car", "bus", "tram", "fuelpump", "bag",
                         "tshirt", "bolt", "wifi", "phone", "film", "gamecontroller", "music.note", "cross.case",
                         "pills", "dumbbell", "book", "graduationcap", "house", "airplane", "bed.double", "person.2",
                         "gift", "heart", "pawprint", "scissors", "wrench.and.screwdriver", "building.columns",
                         "chart.line.uptrend.xyaxis", "printer", "leaf", "ellipsis.circle"]
    private let colors = ["#FF3B30", "#FF9500", "#FFCC00", "#34C759", "#30B0C7", "#007AFF",
                          "#5856D6", "#AF52DE", "#FF2D55", "#A2845E", "#8E8E93"]

    private var parentColor: String? { categories.named(parentName)?.colorHex }

    var body: some View {
        NavigationStack {
            Form {
                TextField(parentName == nil ? "Name (e.g. Pets)" : "Name (e.g. Biryani)", text: $name)
                Section("Icon") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 12) {
                        ForEach(icons, id: \.self) { i in
                            Image(systemName: i)
                                .frame(width: 36, height: 36)
                                .background(icon == i ? Theme.tileSelected : .clear, in: Circle())
                                .onTapGesture { icon = i }
                        }
                    }
                }
                if parentName == nil {
                    Section("Colour") {
                        HStack {
                            ForEach(colors, id: \.self) { c in
                                Circle().fill(Color(hex: c)).frame(width: 26, height: 26)
                                    .overlay(Circle().stroke(Color.primary, lineWidth: colorHex == c ? 2 : 0))
                                    .onTapGesture { colorHex = c }
                            }
                        }
                    }
                }
            }
            .navigationTitle(parentName.map { "New in \($0)" } ?? (isIncome ? "New Income Category" : "New Category"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        context.insert(SpendCategory(name: name.trimmingCharacters(in: .whitespaces),
                                                     icon: icon,
                                                     colorHex: parentColor ?? colorHex,
                                                     sortOrder: nextOrder,
                                                     parentName: parentName,
                                                     isIncome: isIncome))
                        try? context.save()
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty
                              || categories.named(name.trimmingCharacters(in: .whitespaces)) != nil)
                }
            }
        }
    }
}

// MARK: - Saved payees

struct PayeeRulesView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \PayeeRule.payeeName) private var rules: [PayeeRule]

    var body: some View {
        List {
            if rules.isEmpty {
                ContentUnavailableView("No saved payees", systemImage: "person.crop.circle",
                                       description: Text("When you categorise a UPI payment with “Remember” on, the payee and category are saved here and suggested next time."))
            }
            ForEach(rules) { r in
                VStack(alignment: .leading) {
                    Text(r.payeeName.isEmpty ? r.key : r.payeeName).font(.headline)
                    Text("\(r.key) → \(r.categoryName)").font(.caption).foregroundStyle(.secondary)
                }
            }
            .onDelete { idx in
                for i in idx { context.delete(rules[i]) }
                try? context.save()
            }
        }
        .navigationTitle("Saved payees")
    }
}

// MARK: - Parser tester

struct SMSTesterView: View {
    @Query private var accounts: [BankAccount]
    @State private var text = "Sent Rs.250.00 From HDFC Bank A/C *1234 To ZOMATO On 10/12/26 Ref 634512345678 Not You? Call 18002586161"

    private var parsed: ParsedPayment? { SMSParser.parse(text, ownUPIIDs: accounts.flatMap(\.upiIDs)) }

    var body: some View {
        Form {
            Section {
                TextEditor(text: $text).frame(minHeight: 140).font(.callout)
            } header: {
                Text("Paste a debit SMS from your bank")
            }
            Section("What SpendTrack reads") {
                if let p = parsed {
                    LabeledContent("Type", value: p.isDebit ? "Money spent" : "Money received")
                    LabeledContent("Amount", value: p.amount.inr)
                    LabeledContent(p.isDebit ? "Paid to" : "Received from", value: p.payeeName ?? "—")
                    LabeledContent("Their UPI ID", value: p.payeeVPA ?? "—")
                    LabeledContent("Account", value: p.accountLast4.map { "••\($0)" } ?? "—")
                    LabeledContent("UPI Ref", value: p.reference ?? "—")
                } else {
                    Text("Not recognised as a payment – this SMS would be ignored.").foregroundStyle(.secondary)
                }
            }
            Section {
                Text("Note which word your bank uses (\"debited\", \"Sent Rs\" for payments; \"credited\", \"Received\" for money in). Those are the words to use in the Shortcuts automations.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Test SMS")
    }
}

// MARK: - Setup guide

struct AutomationGuideView: View {
    var body: some View {
        List {
            Section {
                Text("iOS doesn't let apps read your SMS or other apps' notifications. Instead, a Shortcuts automation passes each bank debit SMS to SpendTrack the moment it arrives, and SpendTrack asks you what it was for.")
                    .font(.callout)
            }
            Section("Steps") {
                step(1, "Open the **Shortcuts** app → **Automation** tab → **+** (New Automation).")
                step(2, "Choose **Message**. Tap **Message Contains** and type the word your bank uses, e.g. **debited**. Leave Sender empty (bank senders like AX-HDFCBK aren't contacts).")
                step(3, "Select **Run Immediately** and turn **off** \"Notify When Run\". Tap **Next**.")
                step(4, "Tap **New Blank Automation** → **Add Action** → search **SpendTrack** → pick **Log UPI Payment**.")
                step(5, "Tap the **Message text** field in the action and choose the **Shortcut Input** variable (the SMS). Tap **Done**.")
                step(6, "Repeat for other wordings your banks use (e.g. **Sent Rs**). Duplicates are detected automatically by UPI ref number.")
                step(7, "For **money received**, make one more automation with the same steps and the word **credited** (HDFC also uses **Received**). SpendTrack then asks whether it's income or a friend paying you back.")
            }
            Section {
                Text("Prefer not to be pulled out of GPay/PhonePe? Use **Log UPI Payment (Notify)** instead: it saves quietly and sends a notification you tap to categorise. Anything uncategorised also waits on the Home tab.")
                    .font(.footnote)
                Text("Tip: in Settings → Accounts add all your UPI IDs (they all map to the same bank account) so your own ID is never taken as the payee.")
                    .font(.footnote)
            }
        }
        .navigationTitle("Automation setup")
    }

    private func step(_ n: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(n)").font(.headline).frame(width: 26, height: 26)
                .background(Theme.accent.opacity(0.15), in: Circle())
            Text(text)
        }
        .padding(.vertical, 2)
    }
}
