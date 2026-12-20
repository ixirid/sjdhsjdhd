import SwiftUI
import LocalAuthentication

struct ContentView: View {
    @EnvironmentObject var store: Store
    @Environment(\.scenePhase) private var phase
    @State private var input = ""
    @State private var offsetX: CGFloat = 0
    @State private var welcome = false
    @State private var settings = false
    @State private var message = ""
    @State private var now = Date()
    @State private var showScan = false
    @State private var adminEntry = false      // вход в админку, когда кода на главном экране нет
    @State private var scanning = false
    @State private var countdown = 3
    @State private var bioOK = true
    @State private var wentBackground = false
    @State private var nfcActive = false
    @State private var nfcFailed = false
    @State private var reader = NFCReader()

    private var panel: Bool { !store.allowCode && !adminEntry }          // экран без клавиатуры
    private var busy: Bool { scanning || nfcActive }
    private var autoKind: String? {          // что запускается само, когда кода на экране нет
        guard panel else { return nil }
        let f = store.allowFinger, n = store.allowNDEF
        if f && n { return store.autoMethod }
        return f ? "finger" : (n ? "nfc" : nil)
    }
    private var modeKey: String { "\(store.allowFinger)\(store.allowCode)\(store.allowQR)\(store.allowNDEF)" }
    private var remaining: Int {
        max(0, Int((store.lockUntil ?? .distantPast).timeIntervalSince(now).rounded(.up)))
    }
    private var locked: Bool { remaining > 0 }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(white: 0.08), Color(white: 0.18)],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 28) {
                Spacer()
                Image(systemName: "lock.fill").font(.system(size: 44)).foregroundStyle(.white)
                if panel { panelView } else { codeView }
                Spacer()
            }
            if welcome { WelcomeView().transition(.opacity).zIndex(1) }
        }
        .sheet(isPresented: $settings) { SettingsView().environmentObject(store) }
        .fullScreenCover(isPresented: $showScan) {
            ScanSheet(title: "Наведите на код карты") { handleCard($0) }
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { now = $0; tick() }
        .onAppear { autoScan() }
        .onChange(of: phase) { p in
            if p == .background { wentBackground = true }
            else if p == .active && wentBackground { wentBackground = false; countdown = 3; autoScan() }
        }
        .onChange(of: settings) { open in if !open { adminEntry = false; countdown = 3; autoScan() } }
        .onChange(of: modeKey) { _ in adminEntry = false; input = ""; countdown = 3; autoScan() }
    }

    // MARK: экран без клавиатуры (код выключен)
    private var panelView: some View {
        VStack(spacing: 20) {
            Image(systemName: autoKind == "nfc" ? "wave.3.right" : (autoKind == "finger" ? "touchid" : "lock.shield"))
                .font(.system(size: 84)).foregroundStyle(.white.opacity(busy ? 1 : 0.5))
            Text(autoKind == "finger" ? "Приложите палец" : (autoKind == "nfc" ? "Приложите карту или метку" : "Выберите способ входа"))
                .font(.title3).foregroundStyle(.white.opacity(0.8))
            Text(locked ? "Заблокировано: \(remaining) с" : message)
                .font(.footnote).foregroundStyle(.red).frame(height: 18)
            if let k = autoKind {
                Button { nfcFailed = false; runAuto() } label: {
                    Text(busy ? "Сканирование…" : ((k == "finger" && !bioOK) || (k == "nfc" && nfcFailed) ? "Сканировать" : "Сканировать (\(max(countdown, 0)))"))
                        .frame(minWidth: 220)
                }
                .buttonStyle(.borderedProminent).tint(.green).disabled(busy)
            }
            if store.allowFinger && autoKind != "finger" {
                Button { scan() } label: { Label("Отпечаток", systemImage: "touchid").frame(minWidth: 220) }
                    .buttonStyle(.bordered).tint(.white)
            }
            if store.allowQR { qrButton(prominent: true) }
            if store.allowNDEF && autoKind != "nfc" { ndefButton(prominent: true) }
            Button("Войти в админ-панель") { message = ""; input = ""; adminEntry = true }
                .foregroundStyle(.white.opacity(0.7))
        }
    }

    private func qrButton(prominent: Bool) -> some View {
        Button { if locked { Haptics.error() } else { showScan = true } } label: {
            Label("Сканировать код карты", systemImage: "qrcode.viewfinder")
                .font(prominent ? .body : .footnote).frame(minWidth: prominent ? 220 : 0)
        }
        .buttonStyle(.bordered).tint(.white)
    }

    private func ndefButton(prominent: Bool) -> some View {
        Button { if locked { Haptics.error() } else { nfcFailed = false; startNDEF() } } label: {
            Label("Приложить NFC-метку", systemImage: "wave.3.right")
                .font(prominent ? .body : .footnote).frame(minWidth: prominent ? 220 : 0)
        }
        .buttonStyle(.bordered).tint(.white)
    }

    // MARK: ввод кода
    private var codeView: some View {
        VStack(spacing: 24) {
            Text(adminEntry ? "Код администратора" : "Введите код")
                .font(.title3).foregroundStyle(.white.opacity(0.8))
            HStack(spacing: 18) {
                ForEach(0..<4, id: \.self) { i in
                    Circle()
                        .fill(i < input.count ? Color.white : Color.clear)
                        .overlay(Circle().stroke(Color.white.opacity(0.6), lineWidth: 2))
                        .frame(width: 18, height: 18)
                }
            }
            .offset(x: offsetX)
            Text(locked ? "Заблокировано: \(remaining) с" : message)
                .font(.footnote).foregroundStyle(.red).frame(height: 18)
            VStack(spacing: 16) {
                ForEach(rows, id: \.self) { row in
                    HStack(spacing: 24) { ForEach(row, id: \.self) { keyView($0) } }
                }
            }
            if !adminEntry {
                if store.allowQR { qrButton(prominent: false) }
                if store.allowNDEF { ndefButton(prominent: false) }
            }
        }
    }

    private var rows: [[String]] {
        [["1","2","3"],["4","5","6"],["7","8","9"],
         [adminEntry ? "back" : (store.allowFinger ? "bio" : "none"), "0", "del"]]
    }

    @ViewBuilder
    private func keyView(_ key: String) -> some View {
        if key == "none" {
            Color.clear.frame(width: 80, height: 80)
        } else {
            Button { tap(key) } label: {
                Group {
                    if key == "bio" { Image(systemName: "touchid").font(.system(size: 32)) }
                    else if key == "back" { Image(systemName: "arrow.uturn.backward").font(.system(size: 26)) }
                    else if key == "del" { Image(systemName: "delete.left").font(.system(size: 26)) }
                    else { Text(key).font(.system(size: 34, weight: .medium)) }
                }
                .foregroundStyle(.white)
                .frame(width: 80, height: 80)
                .background(Circle().fill(Color.white.opacity(["bio","back","del"].contains(key) ? 0.0 : 0.12)))
            }
        }
    }

    private func tap(_ key: String) {
        message = ""
        switch key {
        case "bio": Haptics.bio(); scan()
        case "back": Haptics.delete(); input = ""; adminEntry = false; countdown = 3
        case "del": Haptics.delete(); if !input.isEmpty { input.removeLast() }
        default:
            guard !locked else { Haptics.error(); return }
            guard input.count < 4 else { return }
            Haptics.tap()
            input += key
            if input.count == 4 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { submit() } }
        }
    }

    private func submit() {
        let r: Store.Result = adminEntry ? (input == store.adminCode ? .admin : .denied) : store.check(input)
        input = ""
        switch r {
        case .admin: store.registerSuccess(); settings = true
        case .ok: store.registerSuccess(); openDoor()
        case .denied:
            message = "Неверный код"
            store.registerFail()
            Haptics.error()
            withAnimation(.linear(duration: 0.05).repeatCount(6, autoreverses: true)) { offsetX = 10 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { offsetX = 0 }
        }
    }

    // MARK: карты и метки
    private func startNDEF() {
        message = ""
        nfcActive = true
        reader.onError = { message = $0; nfcFailed = true }
        reader.onEnd = { nfcActive = false; countdown = 3 }
        reader.start { handleCard($0) }
    }

    private func runAuto() {
        if autoKind == "nfc" { startNDEF() } else { scan() }
    }

    private func handleCard(_ v: String) {
        if store.checkCard(v) { store.registerSuccess(); openDoor() }
        else { store.registerFail(); message = "Карта или метка не распознана"; Haptics.error() }
    }

    // MARK: отпечаток
    private func autoScan() {
        nfcFailed = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            if autoKind != nil, !settings, !welcome, !showScan, !busy { runAuto() }
        }
    }

    private func tick() {
        guard let k = autoKind, !busy, !welcome, !settings, !showScan, phase == .active,
              (k != "finger" || bioOK), (k != "nfc" || !nfcFailed) else { return }
        countdown -= 1
        if countdown <= 0 { countdown = 3; runAuto() }
    }

    private func scan() {
        guard !scanning else { return }
        let ctx = LAContext()
        ctx.localizedFallbackTitle = ""
        var err: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err) else {
            bioOK = false
            message = "Биометрия недоступна"
            return
        }
        bioOK = true
        scanning = true
        ctx.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: "Открыть дверь") { ok, e in
            DispatchQueue.main.async {
                scanning = false
                countdown = 3
                if ok { message = ""; store.registerSuccess(); openDoor(); return }
                let code = (e as? LAError)?.code
                if code == .biometryLockout { message = "Биометрия заблокирована системой" }
                if code != .userCancel { Haptics.error() }
            }
        }
    }

    private func openDoor() {
        Haptics.unlock()
        withAnimation(.easeInOut(duration: 0.4)) { welcome = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + store.openSeconds) {
            withAnimation(.easeInOut(duration: 0.4)) { welcome = false }
            countdown = 3
        }
    }
}

struct WelcomeView: View {
    @State private var phase = false
    var body: some View {
        ZStack {
            Color(red: 0.0, green: 0.35, blue: 0.15)
            LinearGradient(colors: [Color(red: 0.2, green: 0.9, blue: 0.5),
                                    Color(red: 0.65, green: 1.0, blue: 0.75)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .opacity(phase ? 1 : 0)
            VStack(spacing: 20) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 90))
                Text("Добро пожаловать!").font(.largeTitle.bold())
            }
            .foregroundStyle(.white)
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true)) { phase = true }
        }
    }
}
