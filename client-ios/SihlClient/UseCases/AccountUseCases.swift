import Foundation

/// Anwendungsfälle rund ums Konto: Mitteilungen, Rechnungen, Termin-Export,
/// Paketkauf.
@MainActor
struct AccountUseCases {
    private let deps: Dependencies

    init(deps: Dependencies? = nil) { self.deps = deps ?? .current }

    // MARK: Mitteilungen

    struct PushStatus {
        /// In den iOS-Einstellungen abgelehnt — nur dort wieder einschaltbar.
        let denied: Bool
        let enabled: Bool
    }

    func pushStatus() async -> PushStatus {
        let status = await deps.push.authorizationStatus()
        return PushStatus(denied: status == .denied, enabled: await deps.push.isEnabled)
    }

    /// Fragt die Erlaubnis an und meldet das Gerät beim Backend an.
    func enablePush(clientId: String) async -> Bool {
        await deps.push.requestAndRegister(clientId: clientId)
    }

    func disablePush(clientId: String) async {
        await deps.push.disable(clientId: clientId)
    }

    // MARK: Rechnungen, Termine, Pakete

    func qrBill(invoiceNumber: String) async throws -> Data? {
        try await deps.invoices.fetchQrBill(invoiceNumber: invoiceNumber)
    }

    /// Termin als iCal-Datei (.ics).
    func appointmentICS(appointmentId: String) async throws -> Data {
        try await deps.appointments.icsData(appointmentId: appointmentId)
    }

    func purchasePackage(clientId: String, packageId: String) async throws -> (success: Bool, message: String) {
        try await deps.credits.purchasePackage(clientId: clientId, packageId: packageId)
    }
}
