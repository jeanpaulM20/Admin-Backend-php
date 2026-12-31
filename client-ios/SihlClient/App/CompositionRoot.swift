import Foundation

// Composition Root: die einzige Stelle, die konkrete Dienste kennt und sie
// den Schnittstellen der Anwendungsschicht zuordnet.

extension Dependencies {
    /// Die echte Verdrahtung der App.
    static let live = Dependencies(
        session: SessionAdapter(),
        appointments: AppointmentService(),
        chat: ChatService.shared,
        credits: CreditsService.shared,
        invoices: InvoiceService(),
        performance: PerformanceService.shared,
        profile: ProfileService(),
        push: PushNotificationService.shared,
        tours: TourService.shared,
        tourAssistant: TourAssistantAdapter(),
        gpx: GPXAdapter(),
        trainingPlans: TrainingPlanService(),
        workoutPhotos: WorkoutPhotoService.shared,
        workoutUploads: WorkoutUploadService.shared,
        pendingUploads: PendingUploadScheduler.shared,
        images: TokenImageStore.shared,
        events: EventStreamAdapter(),
        voice: RouteVoice.shared,
        sensors: SensorAdapter(),
        makePreferences: { PreferenceService() },
        makePolarAuth: { PolarAuthSession() },
        makeSavedRoutes: { SavedRouteRepository(clientId: $0, isDemo: $1) },
        makeLibre: { LibreRepository() },
        makePlaceSearch: { MapKitPlaceSearchAdapter() },
        makeOneShotLocation: { CoreLocationOneShotAdapter() }
    )

    /// Was ViewModels und Anwendungsfälle ohne eigenes Argument verwenden.
    /// Tests setzen hier Attrappen ein.
    static var current: Dependencies = .live
}
