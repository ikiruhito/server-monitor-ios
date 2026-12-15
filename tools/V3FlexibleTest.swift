import Foundation
let data = FileManager.default.contents(atPath: "tools/fixtures/v3_resources_flexible.json")!
do {
 let r = try JSONDecoder().decode(V3Resources.self, from: data)
 let ps = r.providers ?? []
 print("providers=\(ps.count)")
 print(ps.map { "\($0.providerId ?? "?"):\(String(describing:$0.tokensInToday?.value))/\(String(describing:$0.tokensOutToday?.value))" }.joined(separator: ","))
 exit(ps.count == 5 && ps[0].tokensInToday?.value == 37305 && ps[1].tokensInToday?.value == 37305 && ps[1].tokensOutToday?.value == 873 && ps[4].tokensInToday?.value == 37305 ? 0 : 1)
} catch { print("decode failed: \(error)"); exit(1) }
