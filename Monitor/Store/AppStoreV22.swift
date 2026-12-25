import Foundation

// MARK: - v2.2 写操作

@MainActor
extension AppStore {
    /// 所有危险写操作共用：Face ID → prepare 拿一次性确认码 → execute。
    @discardableResult
    func performOps(
        action: String,
        params: [String: Any],
        reason: String,
        confirmText: String? = nil
    ) async throws -> WriteResponse {
        guard !writeInFlight else { throw APIError.conflict("已有写操作进行中") }
        writeInFlight = true
        defer { writeInFlight = false }

        let cfg = config
        let rev = configRevision
        try await BiometricAuth.confirm(reason: reason)
        guard rev == configRevision, isConfigured else { throw APIError.cancelled }
        let prepared = try await client.opsPrepare(config: cfg, action: action, params: params)
        guard prepared.ok == true,
              let confirmId = prepared.confirmId ?? prepared.confirmCode,
              !confirmId.isEmpty,
              let nonce = prepared.nonce,
              !nonce.isEmpty else {
            throw APIError.badResponse(prepared.humanError)
        }
        guard rev == configRevision, isConfigured else { throw APIError.cancelled }
        let result = try await client.opsExecute(
            config: cfg,
            confirmId: confirmId,
            nonce: nonce,
            confirmText: confirmText ?? prepared.confirmTextExpected
        )
        guard rev == configRevision, isConfigured else { throw APIError.cancelled }
        guard result.ok == true else { throw APIError.badResponse(result.humanError) }
        return result
    }

    @discardableResult
    func operateService(
        _ item: ServiceItem,
        action: String,
        dangerConfirmed: Bool,
        confirmText: String? = nil
    ) async throws -> WriteResponse {
        let unit = item.unit ?? item.unitKey ?? item.serviceId ?? ""
        guard !unit.isEmpty else { throw APIError.badResponse("服务缺少 unit") }
        let params: [String: Any] = [
            "unit": unit,
            "danger_confirmed": dangerConfirmed
        ]
        let verb: String
        switch action {
        case "start": verb = "启动"
        case "stop": verb = "停止"
        default: verb = "重启"
        }
        let result = try await performOps(
            action: "service_\(action)",
            params: params,
            reason: "\(verb) \(item.label ?? unit)",
            confirmText: confirmText
        )
        await loadServices()
        return result
    }

    @discardableResult
    func rebootServer(confirmText: String) async throws -> WriteResponse {
        let confirmation = confirmText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard confirmation == "重启" else {
            throw APIError.badResponse("请输入“重启”以确认")
        }
        let result = try await performOps(
            action: "server_reboot",
            params: ["danger_confirmed": true],
            reason: "重启整台服务器（5 秒后执行）",
            confirmText: confirmation
        )
        return result
    }

    @discardableResult
    func createKey(name: String, scope: String = "write") async throws -> WriteResponse {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw APIError.badResponse("Key 名称不能为空") }
        let result = try await performOps(
            action: "key_create",
            params: ["name": trimmed, "scope": scope],
            reason: "新增 Key：\(trimmed)"
        )
        await loadKeys()
        return result
    }

    @discardableResult
    func disableKey(_ row: MonitorTokenRow) async throws -> WriteResponse {
        guard let name = row.name, !name.isEmpty else { throw APIError.badResponse("Key 缺少名称") }
        let result = try await performOps(
            action: "key_disable",
            params: ["name": name],
            reason: "停用 Key：\(name)"
        )
        await loadKeys()
        return result
    }

    @discardableResult
    func softDeleteKey(_ row: MonitorTokenRow) async throws -> WriteResponse {
        guard let name = row.name, !name.isEmpty else { throw APIError.badResponse("Key 缺少名称") }
        let result = try await performOps(
            action: "key_delete",
            params: ["name": name],
            reason: "软删除 Key：\(name)"
        )
        await loadKeys()
        return result
    }

    @discardableResult
    func sendTeamMessage(to member: String, text: String) async throws -> WriteResponse {
        guard !writeInFlight else { throw APIError.conflict("已有写操作进行中") }
        writeInFlight = true
        defer { writeInFlight = false }
        let cfg = config
        let rev = configRevision
        try await BiometricAuth.confirm(reason: "给 \(member) 发送消息")
        guard rev == configRevision, isConfigured else { throw APIError.cancelled }
        let result = try await client.sendTeamMessage(config: cfg, to: member, text: text)
        guard rev == configRevision, isConfigured else {
            writeInFlight = false
            throw APIError.cancelled
        }
        guard result.ok == true else { throw APIError.badResponse(result.humanError) }
        writeInFlight = false
        await loadTeamMessages()
        return result
    }

    @discardableResult
    func createPriority(title: String, text: String, existingTaskId: String?) async throws -> PriorityTask? {
        guard !writeInFlight else { throw APIError.conflict("已有写操作进行中") }
        writeInFlight = true
        defer { writeInFlight = false }
        let cfg = config
        let rev = configRevision
        try await BiometricAuth.confirm(reason: "启动全系统最高优先级任务")
        guard rev == configRevision, isConfigured else { throw APIError.cancelled }
        let result = try await client.createPriority(
            config: cfg,
            title: title,
            text: text,
            existingTaskId: existingTaskId
        )
        guard rev == configRevision, isConfigured else {
            writeInFlight = false
            throw APIError.cancelled
        }
        guard result.ok == true else { throw APIError.badResponse(result.humanError) }
        writeInFlight = false
        await loadPriority()
        return result.task
    }

    @discardableResult
    func cancelPriority(_ task: PriorityTask) async throws -> WriteResponse {
        guard !writeInFlight else { throw APIError.conflict("已有写操作进行中") }
        writeInFlight = true
        defer { writeInFlight = false }
        guard let id = task.taskId, !id.isEmpty else { throw APIError.badResponse("任务缺少 id") }
        let cfg = config
        let rev = configRevision
        try await BiometricAuth.confirm(reason: "取消最高优先级任务")
        guard rev == configRevision, isConfigured else { throw APIError.cancelled }
        let result = try await client.cancelPriority(config: cfg, id: id)
        guard rev == configRevision, isConfigured else {
            writeInFlight = false
            throw APIError.cancelled
        }
        guard result.ok == true else { throw APIError.badResponse(result.humanError) }
        writeInFlight = false
        await loadPriority()
        return result
    }
}
