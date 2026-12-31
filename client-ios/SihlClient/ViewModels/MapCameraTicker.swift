import Foundation
import CoreLocation
import Observation

/// Zählt Kamerabewegungen der Karte — nur Views, die `tick` lesen, werden
/// dabei neu gezeichnet.
@Observable
final class MapCameraTicker {
    var tick = 0
    /// Kartenmitte der letzten Kamerabewegung (nicht beobachtet)
    @ObservationIgnored var center: CLLocationCoordinate2D?
}
