//
//  RenameGageSheet.swift
//  USGS
//
//  Created by Jonathan Melitski on 12/23/26.
//

import SwiftUI
import USGSShared

struct RenameGageSheet: View {
    @Binding var location: Location?
    @Environment(\.dismiss) private var dismiss

    @State private var title: String = ""
    @State private var subtitle: String = ""

    var body: some View {
        NavigationStack {
            if let location {
                Form {
                    Section {
                        TextField("Name", text: $title, prompt: Text(location.siteName.title))
                        TextField("Location", text: $subtitle, prompt: Text(location.siteName.subtitle ?? "USGS \(location.id)"))
                    }

                    if location.settings.dashboardSettings.titleOverride != nil || location.settings.dashboardSettings.subtitleOverride != nil {
                        Section {
                            Button("Use USGS name", role: .destructive) {
                                title = ""
                                subtitle = ""
                                save()
                            }
                        }
                    }
                }
                .navigationTitle("Rename gage")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { save() }
                    }
                }
                .onAppear {
                    title = location.settings.dashboardSettings.titleOverride ?? ""
                    subtitle = location.settings.dashboardSettings.subtitleOverride ?? ""
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func save() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSubtitle = subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        location = location?.withUpdatedSettings { settings in
            settings.dashboardSettings.titleOverride = trimmedTitle.isEmpty ? nil : trimmedTitle
            settings.dashboardSettings.subtitleOverride = trimmedSubtitle.isEmpty ? nil : trimmedSubtitle
        }
        dismiss()
    }
}

#Preview {
    RenameGageSheet(location: .constant(.sampleData))
}
