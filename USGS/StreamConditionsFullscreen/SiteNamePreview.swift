//
//  SiteNamePreview.swift
//  USGS
//
//  Created by Jonathan Melitski on 12/23/26.
//

import SwiftUI
import USGSShared

#Preview("Site names") {
    let names = [
        "BEAVER KILL AT COOKS FALLS NY",
        "E BR DELAWARE R AT FISHS EDDY NY",
        "WILLOWEMOC CREEK NEAR LIVINGSTON MANOR NY",
        "N FK FLATHEAD R NR COLUMBIA FALLS MT",
        "SOUTH PLATTE RIVER ABV CHEESMAN LAKE, CO",
        "MCKENZIE RIVER NEAR VIDA, OR",
        "ST. JOHNS RIVER @ JACKSONVILLE FL",
        "W CANADA CR BL HINCKLEY DAM NR NEWPORT NY",
        "COLORADO RIVER",
    ]
    List(names, id: \.self) { raw in
        let name = SiteName(raw: raw)
        VStack(alignment: .leading, spacing: 2) {
            Text(name.title)
                .font(.headline)
            Text(name.subtitle ?? "No subtitle")
                .foregroundStyle(.secondary)
            Text(raw)
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }
}
