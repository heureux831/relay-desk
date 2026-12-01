import Foundation
import CoreFoundation

// The CLI owns token semantics. A missing bucket remains absent, including after aggregation.
struct RunMeter {
    typealias Values = [String: Double]
    private var final: Values = [:]
    private var steps: [String: Values] = [:]

    var values: Values {
        guard !steps.isEmpty else { return final }
        var totals = final
        for key in ["inputTokens","outputTokens","cacheRead","cacheWrite","reportedUSD"] where totals[key] == nil {
            let parts = steps.values.compactMap { $0[key] }
            if parts.count == steps.count { totals[key] = parts.reduce(0,+) }
        }
        return totals
    }

    private func fields(_ source: Record, _ mapping: [String:String]) -> Values {
        var result: Values = [:]
        for (from,to) in mapping {
            guard let n = source[from] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
                  n.doubleValue.isFinite, n.doubleValue >= 0,
                  to == "reportedUSD" || n.doubleValue.rounded() == n.doubleValue else { continue }
            result[to] = n.doubleValue
        }
        return result
    }
    mutating func consume(adapter: String, event: Record) {
        let type = event.string("type"), usage = event["usage"] as? Record ?? [:]
        let snake = ["input_tokens":"inputTokens","output_tokens":"outputTokens",
                     "cache_read_input_tokens":"cacheRead","cache_creation_input_tokens":"cacheWrite"]
        let camel = ["inputTokens":"inputTokens","outputTokens":"outputTokens",
                     "cacheReadTokens":"cacheRead","cacheWriteTokens":"cacheWrite"]
        var report: Values = [:], step = ""
        switch (adapter,type) {
        case ("codex","turn.completed"):
            report = fields(usage,["input_tokens":"inputTokens","output_tokens":"outputTokens","cached_input_tokens":"cacheRead"])
        case ("claude","result"):
            report = fields(usage,snake)
            report.merge(fields(event,["total_cost_usd":"reportedUSD"])) { _, new in new }
        case ("gemini","result"):
            report = fields(event["stats"] as? Record ?? [:],["input_tokens":"inputTokens","output_tokens":"outputTokens","cached":"cacheRead"])
        case ("opencode","step_finish"):
            guard let part = event["part"] as? Record, let id = part.string("id").nonempty else { return }
            step = id
            let tokens = part["tokens"] as? Record ?? [:]
            report = fields(tokens,["input":"inputTokens","output":"outputTokens"])
            report.merge(fields(tokens["cache"] as? Record ?? [:],["read":"cacheRead","write":"cacheWrite"])) { _, new in new }
            report.merge(fields(part,["cost":"reportedUSD"])) { _, new in new }
        case ("copilot","assistant.usage"):
            guard let id = event.string("id").nonempty else { return }
            step = id; report = fields(event["data"] as? Record ?? [:],camel)
        case ("cursor","result"):
            report = fields(usage,camel)
            report.merge(fields(usage,snake)) { old, _ in old }
        default: return
        }
        if step.isEmpty { final.merge(report) { _, latest in latest } }
        else { steps[step,default:[:]].merge(report) { _, latest in latest } }
    }
}
