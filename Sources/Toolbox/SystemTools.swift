import SwiftUI
import Combine
import AppKit
import CoreWLAN
import Darwin

// MARK: - System pulse

struct ProcSample: Identifiable, Hashable {
    var pid: Int32
    var cpu: Double
    var memory: Int64
    var command: String
    var id: Int32 { pid }
}

@MainActor @Observable
final class PulseModel {
    var cpu: [Double] = []
    var memUsed: Int64 = 0
    var memTotal = Int64(ProcessInfo.processInfo.physicalMemory)
    var swapUsed: Int64 = 0
    var netIn: [Double] = []
    var netOut: [Double] = []
    var topCPU: [ProcSample] = []
    var topMemory: [ProcSample] = []
    private var lastTicks: (busy: UInt64, total: UInt64)?
    private var lastNet: (inB: UInt64, outB: UInt64, at: Date)?
    @ObservationIgnored private var procTask: Task<Void, Never>?

    func stop() {
        procTask?.cancel()
        procTask = nil
    }

    var thermal: (String, Color) {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: ("Cool", Category.connect.color)
        case .fair: ("Warm", Category.ai.color)
        case .serious: ("Hot, slowing down", Category.social.color)
        case .critical: ("Very hot", Category.play.color)
        @unknown default: ("Unknown", .secondary)
        }
    }

    func sample() {
        if let t = Self.cpuTicks() {
            if let last = lastTicks, t.total > last.total {
                let v = Double(t.busy - last.busy) / Double(t.total - last.total)
                cpu.append(min(1, max(0, v)))
                if cpu.count > 60 { cpu.removeFirst() }
            }
            lastTicks = t
        }
        memUsed = Self.memoryUsed()
        swapUsed = Self.swapUsed()
        let n = Self.netBytes()
        let now = Date()
        if let last = lastNet {
            let dt = max(0.5, now.timeIntervalSince(last.at))
            netIn.append(Self.netRate(prev: last.inB, cur: n.0, dt: dt))
            netOut.append(Self.netRate(prev: last.outB, cur: n.1, dt: dt))
            if netIn.count > 60 { netIn.removeFirst(); netOut.removeFirst() }
        }
        lastNet = (n.0, n.1, now)
        guard procTask == nil else { return }
        procTask = Task {
            defer { procTask = nil }
            let cpuList = await Self.processes(sortFlag: "-r")
            guard !Task.isCancelled else { return }
            let memList = await Self.processes(sortFlag: "-m")
            guard !Task.isCancelled else { return }
            topCPU = cpuList
            topMemory = memList
        }
    }

    /// Bytes/sec between two cumulative counters, clamping to 0 if a counter resets or wraps.
    nonisolated static func netRate(prev: UInt64, cur: UInt64, dt: TimeInterval) -> Double {
        guard cur >= prev, dt > 0 else { return 0 }
        return Double(cur - prev) / dt
    }

    static func cpuTicks() -> (busy: UInt64, total: UInt64)? {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS, let info else { return nil }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride)) }
        var busy: UInt64 = 0, total: UInt64 = 0
        for i in 0..<Int(count) {
            let b = Int(CPU_STATE_MAX) * i
            let user = UInt64(info[b + Int(CPU_STATE_USER)]), sys = UInt64(info[b + Int(CPU_STATE_SYSTEM)])
            let nice = UInt64(info[b + Int(CPU_STATE_NICE)]), idle = UInt64(info[b + Int(CPU_STATE_IDLE)])
            busy += user + sys + nice
            total += user + sys + nice + idle
        }
        return (busy, total)
    }

    /// Matches Activity Monitor's "Memory Used": app memory + wired + compressed.
    static func memoryUsed() -> Int64 {
        var stats = vm_statistics64()
        var size = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let r = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &size) }
        }
        guard r == KERN_SUCCESS else { return 0 }
        let page = Int64(vm_kernel_page_size)
        let app = max(0, Int64(stats.internal_page_count) - Int64(stats.purgeable_count))
        return (app + Int64(stats.wire_count) + Int64(stats.compressor_page_count)) * page
    }

    static func swapUsed() -> Int64 {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return 0 }
        return Int64(usage.xsu_used)
    }

    /// Reads cumulative non-loopback interface byte counters via NET_RT_IFLIST2.
    /// Counters can still wrap at 4 GB on macOS, so `netRate` clamps counter drops safely to 0.
    static func netBytes() -> (UInt64, UInt64) {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var len = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &len, nil, 0) == 0, len > 0 else { return (0, 0) }
        var buf = [UInt8](repeating: 0, count: len)
        guard sysctl(&mib, UInt32(mib.count), &buf, &len, nil, 0) == 0 else { return (0, 0) }
        var inB: UInt64 = 0, outB: UInt64 = 0
        buf.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= len {
                let hdr = (base + offset).assumingMemoryBound(to: if_msghdr.self).pointee
                let step = Int(hdr.ifm_msglen)
                guard step > 0, offset + step <= len else { break }
                if Int32(hdr.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= len {
                    let msg = (base + offset).assumingMemoryBound(to: if_msghdr2.self).pointee
                    if (msg.ifm_flags & IFF_LOOPBACK) == 0 {
                        inB &+= msg.ifm_data.ifi_ibytes
                        outB &+= msg.ifm_data.ifi_obytes
                    }
                }
                offset += step
            }
        }
        return (inB, outB)
    }

    static func processes(sortFlag: String) async -> [ProcSample] {
        let out = await Shell.run("/bin/ps", ["-Acwwo", "pid=,pcpu=,rss=,comm=", sortFlag]).out
        var list: [ProcSample] = []
        for line in out.split(separator: "\n").prefix(7) {
            let parts = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard parts.count == 4, let pid = Int32(parts[0]), let cpu = Double(parts[1]), let rss = Int64(parts[2]) else { continue }
            list.append(ProcSample(pid: pid, cpu: cpu, memory: rss * 1024, command: String(parts[3])))
        }
        return list
    }
}

struct PulseView: View {
    @State private var model = PulseModel()
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        let t = Theme.current
        VStack(spacing: 18) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 18)], spacing: 18) {
                meter("CPU", value: "\(Int(((model.cpu.last ?? 0) * 100).rounded()))%", detail: "\(ProcessInfo.processInfo.activeProcessorCount) cores", series: model.cpu, maxValue: 1, color: t.accent)
                meter("Memory", value: Fmt.bytes(model.memUsed), detail: "of \(Fmt.bytes(model.memTotal))\(model.swapUsed > 0 ? " · swap \(Fmt.bytes(model.swapUsed))" : "")",
                      series: [Double(model.memUsed) / Double(max(model.memTotal, 1))], maxValue: 1, color: Category.work.color, bar: true)
                meter("Network", value: "↓ \(rate(model.netIn.last))", detail: "↑ \(rate(model.netOut.last))", series: model.netIn, maxValue: max(model.netIn.max() ?? 1, 50_000), color: ToolID.network.tint)
                VStack(alignment: .leading, spacing: 10) {
                    CardHeader(title: "Temperature", symbol: "thermometer.medium")
                    Text(model.thermal.0).font(.system(size: 22, weight: .regular, design: t.numeralDesign)).foregroundStyle(model.thermal.1)
                    Text("Up \(Fmt.duration(ProcessInfo.processInfo.systemUptime))").font(.system(size: 11.5)).foregroundStyle(Ink.o(0.5))
                    Spacer(minLength: 0)
                }
                .glassCard()
            }

            AdaptiveColumns {
                ToolCard("Using the most CPU", symbol: "cpu") {
                    ForEach(model.topCPU) { p in ProcRow(proc: p, value: String(format: "%.0f%%", p.cpu)) }
                }
                ToolCard("Using the most memory", symbol: "memorychip") {
                    ForEach(model.topMemory) { p in ProcRow(proc: p, value: Fmt.bytes(p.memory)) }
                }
            }

            HStack {
                Text("Mac feeling slow? A single app near the top of both lists is usually the cause. Quitting it frees the memory straight away.")
                    .font(.system(size: 11.5)).foregroundStyle(Ink.o(0.5))
                Spacer()
                Button("Open Activity Monitor") {
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
                }
                .softButton(compact: true)
            }
        }
        .onAppear { model.sample() }
        .onDisappear { model.stop() }
        .onReceive(timer) { _ in if !Motion.shared.paused { model.sample() } }
    }

    private func rate(_ v: Double?) -> String { "\(Fmt.bytes(Int64(v ?? 0)))/s" }

    private func meter(_ title: String, value: String, detail: String, series: [Double], maxValue: Double, color: Color, bar: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(title: title, symbol: title == "CPU" ? "cpu" : (title == "Memory" ? "memorychip" : "arrow.up.arrow.down"))
            Text(value).font(.system(size: 22, weight: .regular, design: Theme.current.numeralDesign)).monospacedDigit().foregroundStyle(Ink.c)
                .contentTransition(.numericText())
            Text(detail).font(.system(size: 11.5)).foregroundStyle(Ink.o(0.5)).lineLimit(1)
            if bar {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Ink.o(0.08))
                        Capsule().fill(color).frame(width: g.size.width * CGFloat(min(1, series.last ?? 0)))
                    }
                }
                .frame(height: 8).padding(.top, 14)
            } else {
                Sparkline(values: series, maxValue: maxValue, color: color).frame(height: 30)
            }
        }
        .glassCard()
    }
}

struct Sparkline: View {
    var values: [Double]
    var maxValue: Double
    var color: Color
    var body: some View {
        GeometryReader { g in
            let pts = values.enumerated().map { i, v in
                CGPoint(x: g.size.width * CGFloat(i) / CGFloat(max(59, 1)), y: g.size.height * (1 - CGFloat(min(1, v / max(maxValue, 0.0001)))))
            }
            if pts.count > 1 {
                Path { p in p.move(to: CGPoint(x: pts[0].x, y: g.size.height)); pts.forEach { p.addLine(to: $0) }; p.addLine(to: CGPoint(x: pts.last!.x, y: g.size.height)) }
                    .fill(color.opacity(0.18))
                Path { p in p.addLines(pts) }.stroke(color, style: StrokeStyle(lineWidth: 1.8, lineJoin: .round))
            }
        }
    }
}

struct ProcRow: View {
    var proc: ProcSample
    var value: String
    @State private var confirm = false

    var body: some View {
        let app = NSRunningApplication(processIdentifier: proc.pid)
        HStack(spacing: 10) {
            if let icon = app?.icon { Image(nsImage: icon).resizable().frame(width: 22, height: 22) }
            else { Image(systemName: "gearshape").frame(width: 22, height: 22).foregroundStyle(Ink.o(0.4)) }
            Text(app?.localizedName ?? proc.command).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
            Spacer()
            Text(value).font(.system(size: 12.5, weight: .semibold)).monospacedDigit()
            if let app, app.activationPolicy == .regular, app.bundleIdentifier != Bundle.main.bundleIdentifier {
                Button("Quit") { app.terminate() }
                    .softButton(compact: true)
                    .contextMenu { Button("Force Quit", role: .destructive) { confirm = true } }
                    .confirmationDialog("Force quit \(app.localizedName ?? "this app")?", isPresented: $confirm) {
                        Button("Force Quit", role: .destructive) { app.forceTerminate() }
                    } message: { Text("Unsaved changes in it will be lost.") }
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Network

struct SpeedResult {
    var down: Double?
    var up: Double?
    var responsiveness: Double?
    var latency: Double?
    var interface: String?
}

@MainActor @Observable
final class NetworkModel {
    var testing = false
    var result: SpeedResult?
    var started: Date?
    var error: String?
    var wifi: (ssid: String?, rssi: Int, noise: Int, rate: Double, channel: Int?)?
    var addresses: [(String, String)] = []

    func refreshInfo() {
        if let i = CWWiFiClient.shared().interface(), i.powerOn() {
            wifi = (i.ssid(), i.rssiValue(), i.noiseMeasurement(), i.transmitRate(), i.wlanChannel()?.channelNumber)
        } else { wifi = nil }
        addresses = Self.localAddresses()
    }

    func runTest() {
        testing = true; error = nil; started = Date()
        Task {
            let r = await Shell.run("/usr/bin/networkQuality", ["-c"])
            testing = false
            guard let data = r.out.data(using: .utf8), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                error = "The test couldn't run. Check that you're online and try again."
                return
            }
            func num(_ k: String) -> Double? { (json[k] as? NSNumber)?.doubleValue }
            result = SpeedResult(down: num("dl_throughput"), up: num("ul_throughput"),
                                 responsiveness: num("responsiveness") ?? num("dl_responsiveness"),
                                 latency: num("base_rtt"), interface: json["interface_name"] as? String)
        }
    }

    static func localAddresses() -> [(String, String)] {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(ifaddr) }
        var out: [(String, String)] = []
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let ifa = ptr.pointee
            guard let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: ifa.ifa_name)
            guard !name.hasPrefix("lo") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
            out.append((name, String(cString: host)))
        }
        return out
    }

    static func mbps(_ bps: Double?) -> String {
        guard let bps else { return "–" }
        let m = bps / 1_000_000
        return m >= 100 ? String(format: "%.0f", m) : String(format: "%.1f", m)
    }
}

struct NetworkView: View {
    @State private var model = NetworkModel()

    var body: some View {
        let t = Theme.current
        VStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .center, spacing: 40) {
                    speed("Download", model.result?.down, symbol: "arrow.down.circle.fill", tint: ToolID.network.tint)
                    speed("Upload", model.result?.up, symbol: "arrow.up.circle.fill", tint: Category.create.color)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.result?.responsiveness.map { verdict($0) } ?? "–")
                            .font(.system(size: 22, weight: .regular, design: t.numeralDesign)).foregroundStyle(Ink.c)
                        Text("Responsiveness\(model.result?.responsiveness.map { " · \(Int($0)) RPM" } ?? "")")
                            .font(.system(size: 11.5, weight: .medium)).foregroundStyle(Ink.o(0.5))
                    }
                    Spacer()
                    if model.testing {
                        VStack(spacing: 6) {
                            ProgressView().controlSize(.regular)
                            TimelineView(.periodic(from: .now, by: 1)) { tl in
                                Text("Testing… \(Int(tl.date.timeIntervalSince(model.started ?? tl.date)))s").font(.system(size: 11)).foregroundStyle(Ink.o(0.5)).monospacedDigit()
                            }
                        }
                    } else {
                        Button(model.result == nil ? "Run speed test" : "Test again") { model.runTest() }.accentButton()
                    }
                }
                if let e = model.error {
                    Label(e, systemImage: "wifi.exclamationmark").font(.system(size: 12)).foregroundStyle(Category.social.color)
                }
                Text("Uses macOS's built-in networkQuality test with Apple's servers. Responsiveness shows how laggy calls and games feel, which raw speed doesn't capture.")
                    .font(.system(size: 11.5)).foregroundStyle(Ink.o(0.5))
            }
            .glassCard(padding: 24)

            AdaptiveColumns {
                ToolCard("Wi-Fi", symbol: "wifi") {
                    if let w = model.wifi {
                        InfoRow(label: "Network", value: w.ssid ?? "Hidden by macOS")
                        InfoRow(label: "Signal", value: "\(w.rssi) dBm · \(signal(w.rssi))", tint: w.rssi > -67 ? Category.connect.color : (w.rssi > -75 ? Category.ai.color : Category.play.color))
                        InfoRow(label: "Noise", value: "\(w.noise) dBm")
                        InfoRow(label: "Link speed", value: "\(Int(w.rate)) Mbps")
                        if let c = w.channel { InfoRow(label: "Channel", value: "\(c)") }
                        if w.ssid == nil {
                            Text("macOS only shares the network name with apps that have Location access.").font(.system(size: 11)).foregroundStyle(Ink.o(0.45))
                        }
                    } else {
                        Text("Wi-Fi is off or not in use.").font(.system(size: 12.5)).foregroundStyle(Ink.o(0.55))
                    }
                }
                ToolCard("This Mac", symbol: "desktopcomputer") {
                    ForEach(model.addresses, id: \.1) { a in InfoRow(label: a.0 == "en0" ? "Local IP (en0)" : "Local IP (\(a.0))", value: a.1) }
                    if model.addresses.isEmpty { Text("Not connected to a network.").font(.system(size: 12.5)).foregroundStyle(Ink.o(0.55)) }
                    HStack {
                        Button("Flush DNS…") { Task { Toast.shared.show(await Shell.runAsAdmin("dscacheutil -flushcache; killall -HUP mDNSResponder") ? "DNS cache cleared" : "Cancelled") } }
                        Button("Wireless Diagnostics") {
                            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Library/CoreServices/Applications/Wireless Diagnostics.app"))
                        }
                    }
                    .softButton(compact: true)
                    .padding(.top, 4)
                }
            }
        }
        .onAppear { model.refreshInfo() }
    }

    private func speed(_ title: String, _ v: Double?, symbol: String, tint: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 26)).foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(NetworkModel.mbps(v)).font(.system(size: 34, weight: .regular, design: Theme.current.numeralDesign)).monospacedDigit().contentTransition(.numericText())
                    Text("Mbps").font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.o(0.5))
                }
                Text(title).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Ink.o(0.5))
            }
        }
    }

    private func verdict(_ rpm: Double) -> String { rpm >= 1000 ? "Snappy" : (rpm >= 300 ? "Fine" : "Laggy") }
    private func signal(_ rssi: Int) -> String { rssi > -60 ? "excellent" : (rssi > -67 ? "good" : (rssi > -75 ? "fair" : "weak")) }
}

// MARK: - Ports

struct ListeningPort: Identifiable, Hashable {
    var port: Int
    var pid: Int32
    var command: String
    var address: String
    var folder: String?
    var id: String { "\(pid):\(port)" }
}

@MainActor @Observable
final class PortsModel {
    var ports: [ListeningPort] = []
    var loaded = false
    var query = ""
    var stopping: Set<Int32> = []
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    /// Refreshes listening ports without overlapping `lsof` runs.
    /// `fresh: false` (timer ticks) shares an in-flight scan; `fresh: true` (after stopping a process)
    /// waits for any in-flight scan and then runs a new one so the result always reflects the stop.
    func load(fresh: Bool = false) async {
        while let current = loadTask {
            await current.value
            if !fresh { return }
        }
        let task = Task {
            defer { loadTask = nil }
            await fetch()
        }
        loadTask = task
        await task.value
    }

    private func fetch() async {
        let out = await Shell.run("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-F", "pcn"]).out
        var list: [ListeningPort] = []
        var pid: Int32 = 0, cmd = ""
        for line in out.split(separator: "\n") {
            switch line.first {
            case "p": pid = Int32(line.dropFirst()) ?? 0
            case "c": cmd = String(line.dropFirst())
            case "n":
                let name = String(line.dropFirst())
                guard let colon = name.lastIndex(of: ":"), let port = Int(name[name.index(after: colon)...]) else { continue }
                if !list.contains(where: { $0.pid == pid && $0.port == port }) {
                    list.append(ListeningPort(port: port, pid: pid, command: cmd, address: String(name[..<colon])))
                }
            default: break
            }
        }
        let pids = Set(list.map(\.pid)).map(String.init).joined(separator: ",")
        if !pids.isEmpty {
            let cwd = await Shell.run("/usr/sbin/lsof", ["-a", "-d", "cwd", "-p", pids, "-F", "pn"]).out
            var folders: [Int32: String] = [:]
            var cur: Int32 = 0
            for line in cwd.split(separator: "\n") {
                if line.first == "p" { cur = Int32(line.dropFirst()) ?? 0 }
                if line.first == "n" { folders[cur] = String(line.dropFirst()) }
            }
            for i in list.indices {
                if let f = folders[list[i].pid], f != "/" { list[i].folder = f.replacingOccurrences(of: NSHomeDirectory(), with: "~") }
            }
        }
        ports = list.sorted { $0.port < $1.port }
        loaded = true
    }

    func stop(_ p: ListeningPort, force: Bool) {
        stopping.insert(p.pid)
        kill(p.pid, force ? SIGKILL : SIGTERM)
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            await load(fresh: true)
            stopping.remove(p.pid)
            Toast.shared.show(ports.contains { $0.pid == p.pid } ? "\(p.command) is still running. Try Force stop." : "Port \(p.port) is free")
        }
    }
}

struct PortsView: View {
    @State private var model = PortsModel()
    @State private var confirm: ListeningPort?
    private let timer = Timer.publish(every: 4, on: .main, in: .common).autoconnect()

    var body: some View {
        let list = model.ports.filter { model.query.isEmpty || "\($0.port) \($0.command) \($0.folder ?? "")".localizedCaseInsensitiveContains(model.query) }
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Ink.o(0.5))
                    TextField("Port, app or folder", text: $model.query).textFieldStyle(.plain)
                }
                .padding(.horizontal, 12).padding(.vertical, 8).pillSurface().frame(width: 280)
                Spacer()
                Text("Your processes listening for connections. Refreshes every few seconds.").font(.system(size: 11.5)).foregroundStyle(Ink.o(0.5))
            }
            if list.isEmpty {
                Text(model.loaded ? "Nothing is listening on a port right now." : "Looking…")
                    .font(.system(size: 13)).foregroundStyle(Ink.o(0.55)).frame(maxWidth: .infinity).padding(.vertical, 40)
            }
            VStack(spacing: 6) {
                ForEach(list) { p in
                    let app = NSRunningApplication(processIdentifier: p.pid)
                    HStack(spacing: 14) {
                        Text(String(p.port)).font(.system(size: 20, weight: .semibold, design: .monospaced)).foregroundStyle(ToolID.ports.tint)
                            .frame(width: 84, alignment: .leading)
                        if let icon = app?.icon { Image(nsImage: icon).resizable().frame(width: 22, height: 22) }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app?.localizedName ?? p.command).font(.system(size: 13, weight: .semibold))
                            Text([p.folder, "pid \(p.pid)", p.address == "*" ? "all interfaces" : p.address].compactMap { $0 }.joined(separator: " · "))
                                .font(.system(size: 11)).foregroundStyle(Ink.o(0.5)).lineLimit(1).truncationMode(.middle)
                        }
                        Spacer()
                        Button { NSWorkspace.shared.open(URL(string: "http://localhost:\(p.port)")!) } label: { Image(systemName: "safari") }
                            .help("Open http://localhost:\(p.port)")
                        Button { Pasteboard.copy("localhost:\(p.port)") } label: { Image(systemName: "doc.on.doc") }.help("Copy address")
                        if model.stopping.contains(p.pid) { ProgressView().controlSize(.small) }
                        else { Button("Stop") { confirm = p } }
                    }
                    .softButton(compact: true)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Ink.o(0.04)))
                }
            }
        }
        .glassCard(padding: 20)
        .task { await model.load() }
        .onReceive(timer) { _ in if !Motion.shared.paused { Task { await model.load() } } }
        .confirmationDialog("Stop \(confirm?.command ?? "") on port \(confirm.map { String($0.port) } ?? "")?", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }), presenting: confirm) { p in
            Button("Stop") { model.stop(p, force: false) }
            Button("Force stop", role: .destructive) { model.stop(p, force: true) }
        } message: { _ in
            Text("Stop asks the process to shut down cleanly. Force stop ends it immediately, and unsaved work in it is lost.")
        }
    }
}
