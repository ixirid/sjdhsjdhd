import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State private var showAdd = false
    @AppStorage("nfcUniversal") private var nfcUniversal = true
    @State private var showAddCard = false
    @State private var showAddNDEF = false
    @State private var newAdmin = ""

    private var adminValid: Bool { newAdmin.count == 4 && newAdmin.allSatisfy(\.isNumber) }

    var body: some View {
        NavigationStack {
            Form {
                Section("Дверь") {
                    Stepper(value: $store.openSeconds, in: 1...60, step: 1) {
                        Text("Время открытия: \(Int(store.openSeconds)) с")
                    }
                }
                Section("Способы входа") {
                    Toggle("Отпечаток", isOn: $store.allowFinger)
                    Toggle("Код", isOn: $store.allowCode)
                    Toggle("Код карты (QR/штрихкод)", isOn: $store.allowQR)
                    Toggle("NFC-карты и метки", isOn: $store.allowNDEF)
                    Toggle("Читать все типы меток", isOn: $nfcUniversal)
                    Text("Все типы: NTAG, MIFARE Ultralight/DESFire/Plus, банковские и транспортные карты ISO 7816, ISO 15693, FeliCa. Если выдаёт ошибку 202, выключи: тогда читаются только NDEF-метки.")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("Оставь один способ, получится режим «только …». Если код выключен, в админку ведёт кнопка «Войти в админ-панель» на главном экране (при отпечатке: сначала отмена на окне отпечатка).")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if store.allowFinger && store.allowNDEF && !store.allowCode {
                    Section("Авто-окно при открытии") {
                        Picker("Что запускать само", selection: $store.autoMethod) {
                            Text("Отпечаток").tag("finger")
                            Text("NFC-метка").tag("nfc")
                        }.pickerStyle(.segmented)
                    }
                }
                Section("Защита от подбора") {
                    Toggle("Блокировать после ошибок", isOn: $store.lockEnabled)
                    if store.lockEnabled {
                        Stepper("Ошибок до блокировки: \(store.maxAttempts)", value: $store.maxAttempts, in: 1...10)
                        Stepper("Блокировка: \(store.lockSeconds) с", value: $store.lockSeconds, in: 10...3600, step: 10)
                        Toggle("Увеличивать время при повторах", isOn: $store.escalate)
                    }
                }
                Section("Админ-код") {
                    SecureField("Новый 4-значный код", text: $newAdmin).keyboardType(.numberPad)
                    Button("Сменить админ-код") {
                        store.adminCode = newAdmin
                        newAdmin = ""
                    }.disabled(!adminValid)
                }
                Section("Коды доступа") {
                    if store.codes.isEmpty {
                        Text("Пока нет кодов").foregroundStyle(.secondary)
                    }
                    ForEach(store.codes) { c in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.name).font(.headline)
                            Text(c.summary).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .onDelete { store.codes.remove(atOffsets: $0) }
                    Button("Добавить код") { showAdd = true }
                    Button("Добавить карту (скан кода)") { showAddCard = true }
                    Button("Добавить NFC-метку") { showAddNDEF = true }
                }
            }
            .navigationTitle("Настройки")
            .sheet(isPresented: $showAddCard) { AddCodeView(card: true).environmentObject(store) }
            .sheet(isPresented: $showAddNDEF) { AddCodeView(card: true, ndef: true).environmentObject(store) }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Готово") { dismiss() } }
            }
            .sheet(isPresented: $showAdd) { AddCodeView().environmentObject(store) }
        }
    }
}

struct AddCodeView: View {
    var card = false
    var ndef = false
    @State private var reader = NFCReader()
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State private var scanned: String?
    @State private var showScan = false
    @State private var name = ""
    @State private var code = ""
    @State private var maxUses = 0
    @State private var hasExpiry = false
    @State private var expiry = Date().addingTimeInterval(86400)

    private var canSave: Bool {
        if card { return scanned != nil && !store.codes.contains { $0.uid == scanned } }
        return code.count == 4 && code != store.adminCode && !store.codes.contains { $0.code == code && $0.uid == nil }
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField(card ? "Имя (например, Банковская)" : "Имя (например, Курьер)", text: $name)
                if card {
                    Button(scanned == nil ? (ndef ? "Приложить NFC-метку" : "Сканировать код карты") : "Считано …\(scanned!.suffix(4)) (ещё раз?)") {
                        if ndef { reader.onError = { _ in }; reader.start { scanned = $0 } } else { showScan = true }
                    }
                } else {
                    TextField("Код (4 цифры)", text: $code)
                        .keyboardType(.numberPad)
                        .onChange(of: code) { v in code = String(v.filter(\.isNumber).prefix(4)) }
                }
                Section("Лимиты") {
                    Stepper(maxUses == 0 ? "Использований: без лимита" : "Использований: \(maxUses)",
                            value: $maxUses, in: 0...999)
                    Toggle("Ограничить по дате", isOn: $hasExpiry)
                    if hasExpiry { DatePicker("Действует до", selection: $expiry) }
                }
            }
            .navigationTitle(card ? "Новая карта" : "Новый код")
            .fullScreenCover(isPresented: $showScan) {
                ScanSheet(title: "Наведите на код на карте") { scanned = $0 }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        store.codes.append(AccessCode(name: name.isEmpty ? "Без имени" : name,
                                                      code: card ? "" : code, maxUses: maxUses,
                                                      expiresAt: hasExpiry ? expiry : nil,
                                                      uid: card ? scanned : nil))
                        dismiss()
                    }.disabled(!canSave)
                }
            }
        }
    }
}
