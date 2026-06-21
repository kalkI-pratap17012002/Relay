import SwiftUI

struct SecurityAuditView: View {
    @StateObject private var auditor = SecurityAuditor()
    @ObservedObject var trustStore: TrustStore

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("Security Audit")
                    .font(.headline)
                Spacer()
                if auditor.isRunning {
                    ProgressView()
                        .controlSize(.small)
                }
                Button("Run Audit") {
                    auditor.runFullAudit(trustStore: trustStore)
                }
                .buttonStyle(.borderedProminent)
                .disabled(auditor.isRunning)
            }

            if !auditor.results.isEmpty {
                HStack(spacing: 16) {
                    Label("\(auditor.passedCount) Passed", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Label("\(auditor.failedCount) Failed", systemImage: "xmark.circle.fill")
                        .foregroundStyle(auditor.failedCount > 0 ? .red : .secondary)
                }
                .font(.subheadline)

                List(auditor.results, id: \.checkName) { result in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: result.passed ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(result.passed ? .green : .red)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(result.checkName)
                                .font(.subheadline)
                                .fontWeight(.medium)
                            Text(result.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "shield.lefthalf.filled")
                        .font(.system(size: 36))
                        .foregroundStyle(.secondary)
                    Text("Run the security audit to verify all security checks")
                        .foregroundStyle(.secondary)
                }
                .frame(maxHeight: .infinity)
            }
        }
        .padding()
    }
}
