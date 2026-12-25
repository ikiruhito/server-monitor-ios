import Foundation
import LocalAuthentication

/// 写操作统一 Face ID 闸门。
///
/// 不降级为无确认写操作：设备没有 Face ID、未录入或用户取消，都直接失败，
/// 由 UI 显示原因。密码回退不在本版范围内，避免“以为确认了”的歧义。
enum BiometricAuth {
    static func confirm(reason: String) async throws {
        let context = LAContext()
        context.localizedCancelTitle = "取消"
        context.localizedFallbackTitle = ""
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            throw APIError.faceIDUnavailable(error?.localizedDescription ?? "设备未启用 Face ID")
        }
        guard context.biometryType == .faceID else {
            throw APIError.faceIDUnavailable("设备未启用 Face ID")
        }

        do {
            try Task.checkCancellation()
            let ok: Bool = try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Bool, Error>) in
                    context.evaluatePolicy(
                        .deviceOwnerAuthenticationWithBiometrics,
                        localizedReason: reason
                    ) { (success: Bool, authError: Error?) in
                        if success {
                            continuation.resume(returning: true)
                        } else if let authError {
                            continuation.resume(throwing: authError)
                        } else {
                            continuation.resume(throwing: APIError.faceIDRequired)
                        }
                    }
                }
            } onCancel: {
                context.invalidate()
            }
            guard ok else { throw APIError.faceIDRequired }
            try Task.checkCancellation()
        } catch is CancellationError {
            throw APIError.cancelled
        } catch let err as LAError {
            switch err.code {
            case .userCancel, .appCancel, .systemCancel:
                throw APIError.cancelled
            case .biometryNotAvailable, .biometryNotEnrolled, .biometryLockout:
                throw APIError.faceIDUnavailable(err.localizedDescription)
            default:
                if Task.isCancelled { throw APIError.cancelled }
                throw APIError.faceIDRequired
            }
        } catch let err as APIError {
            throw err
        } catch {
            throw APIError.faceIDRequired
        }
    }
}
