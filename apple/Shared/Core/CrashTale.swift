import Foundation

/// Where the app was when it stopped by itself, out of what iOS says about it afterwards (MetricKit's "call stack tree"): the parts of the
/// program that were called one from the other, the last one first. Only numbers, which mean something to whoever built it.
enum CrashTale {
    static func frames(_ json: Data, most: Int = 16) -> [String] {
        guard let j = try? J.parse(String(decoding: json, as: UTF8.self)) else { return [] }
        let stacks = j["callStacks"].array
        guard let s = stacks.first(where: { $0["threadAttributed"].str == "true" }) ?? stacks.first else { return [] }
        var out: [String] = [], f = s["callStackRootFrames"].array.first
        while let one = f, out.count < 200 {
            let name = one["binaryName"].str
            out.append("\(name.isEmpty ? "?" : name)+\(one["offsetIntoBinaryTextSegment"].int(0))")
            f = one["subFrames"].array.first
        }
        // The one that crashed is at one end of it: where the system's own first function isn't.
        if let last = out.last, last.hasPrefix("dyld") || last.hasPrefix("libsystem_pthread") { return Array(out.prefix(most)) }
        return Array(out.reversed().prefix(most))
    }
}
