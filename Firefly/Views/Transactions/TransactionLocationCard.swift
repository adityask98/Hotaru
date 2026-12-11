import MapKit
import SwiftUI

/// Inline map for a transaction's recorded location.
///
/// The location comes from Firefly's native `latitude`/`longitude` fields, falling back to the
/// marker older Hotaru versions wrote into the notes — see `TransactionLocation.resolve(for:)` and
/// `docs/LOCATION_IN_NOTES.md`. Accuracy only exists when a marker is present; a missing place name
/// is looked up when the card appears.
struct TransactionLocationCard: View {
    let location: TransactionLocation

    /// Place name looked up for a location that arrived without one.
    @State private var lookedUpName: String?

    private var placeName: String? {
        location.name ?? lookedUpName
    }

    /// Tight enough to show the street, loose enough that a mediocre fix doesn't look precise.
    private static let span = MKCoordinateSpan(latitudeDelta: 0.004, longitudeDelta: 0.004)

    private var region: MKCoordinateRegion {
        MKCoordinateRegion(center: location.coordinate, span: Self.span)
    }

    private var caption: String? {
        var parts: [String] = []

        if let name = placeName {
            parts.append(name)
        }

        if let accuracy = location.accuracy, accuracy > 0 {
            parts.append("±\(Int(accuracy.rounded())) m")
        }

        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Map(initialPosition: .region(region), interactionModes: []) {
                Marker(placeName ?? "Transaction", coordinate: location.coordinate)

                if let accuracy = location.accuracy, accuracy > 0 {
                    MapCircle(center: location.coordinate, radius: accuracy)
                        .foregroundStyle(Color.accentColor.opacity(0.15))
                        .stroke(Color.accentColor.opacity(0.4), lineWidth: 1)
                }
            }
            .frame(height: 180)
            // The map is inert so it never steals the parent ScrollView's gestures; tapping the card
            // hands off to Maps instead.
            .allowsHitTesting(false)

            if let caption {
                HStack(spacing: 6) {
                    Text(caption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "arrow.up.forward.app")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal)
                .padding(.vertical, 10)
            }
        }
        .frame(maxWidth: .infinity)
        .cardBackground()
        .clipShape(.rect(cornerRadius: CardStyle.cornerRadius, style: .continuous))
        .contentShape(.rect(cornerRadius: CardStyle.cornerRadius, style: .continuous))
        .onTapGesture(perform: openInMaps)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(caption.map { "Location: \($0)" } ?? "Transaction location")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens in Maps")
        .task(id: location) {
            guard location.name == nil else { return }
            lookedUpName = await PlaceNameLookup.name(
                for: CLLocation(latitude: location.latitude, longitude: location.longitude)
            )
        }
    }

    private func openInMaps() {
        let item = MKMapItem(
            location: CLLocation(latitude: location.latitude, longitude: location.longitude),
            address: nil
        )
        item.name = placeName ?? "Transaction"
        item.openInMaps()
    }
}
