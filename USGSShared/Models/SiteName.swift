//
//  SiteName.swift
//  USGS
//
//  Created by Jonathan Melitski on 12/23/26.
//

import Foundation

public struct SiteName: Hashable, Sendable {
    public let raw: String
    public let waterbody: String
    public let relation: String?
    public let place: String?
    public let stateCode: String?

    public var state: String? {
        stateCode.flatMap { Self.states[$0] }
    }

    public var title: String {
        waterbody
    }

    public var subtitle: String? {
        if let relation, let place {
            if let state {
                return "\(relation) \(place), \(state)"
            }
            return "\(relation) \(place)"
        }
        return state
    }

    public init(raw: String) {
        self.raw = raw

        var tokens = raw
            .uppercased()
            .replacingOccurrences(of: ".", with: " ")
            .split(whereSeparator: { $0 == " " || $0 == "," })
            .map(String.init)

        if tokens.count > 1, let last = tokens.last, Self.states[last] != nil {
            self.stateCode = last
            tokens.removeLast()
        } else {
            self.stateCode = nil
        }

        let relationIndex = tokens.indices.dropFirst().dropLast().first(where: { Self.relations[tokens[$0]] != nil })

        if let relationIndex {
            self.waterbody = Self.humanize(Array(tokens[..<relationIndex]))
            self.relation = Self.relations[tokens[relationIndex]]
            self.place = Self.humanize(Array(tokens[(relationIndex + 1)...]))
        } else {
            let humanized = Self.humanize(tokens)
            self.waterbody = humanized.isEmpty ? raw : humanized
            self.relation = nil
            self.place = nil
        }
    }

    static func humanize(_ tokens: [String]) -> String {
        var words: [String] = []
        for (index, token) in tokens.enumerated() {
            let next = index + 1 < tokens.count ? tokens[index + 1] : nil
            words.append(expand(token, isFirst: index == 0, next: next))
        }

        return words.enumerated().map { index, word in
            if index > 0, smallWords.contains(word.lowercased()) {
                return word.lowercased()
            }
            return word
        }.joined(separator: " ")
    }

    static func expand(_ token: String, isFirst: Bool, next: String?) -> String {
        if let relation = relations[token], !isFirst {
            return relation
        }
        if let direction = directions[token] {
            let precedesBranch = next.map { branchWords.contains($0) } ?? false
            if precedesBranch || (isFirst && token != "M") {
                return direction
            }
        }
        if token == "R" || token == "RV" {
            return isFirst ? "R" : "River"
        }
        if let expansion = abbreviations[token] {
            return expansion
        }
        return titleCase(token)
    }

    static func titleCase(_ token: String) -> String {
        if token.allSatisfy(\.isNumber) {
            return token
        }
        let lower = token.lowercased()
        if lower.first?.isNumber == true {
            return lower
        }
        var result = lower.capitalized
        if lower.hasPrefix("mc"), lower.count > 2 {
            let rest = lower.dropFirst(2)
            result = "Mc" + rest.prefix(1).uppercased() + rest.dropFirst()
        } else if lower.hasPrefix("o'"), lower.count > 2 {
            let rest = lower.dropFirst(2)
            result = "O'" + rest.prefix(1).uppercased() + rest.dropFirst()
        }
        return result
    }

    static let relations: [String: String] = [
        "AT": "at", "@": "at",
        "NEAR": "near", "NR": "near",
        "ABOVE": "above", "AB": "above", "ABV": "above",
        "BELOW": "below", "BL": "below", "BLW": "below",
    ]

    static let directions: [String: String] = [
        "N": "North", "S": "South", "E": "East", "W": "West", "M": "Middle",
    ]

    static let branchWords: Set<String> = ["FK", "FORK", "BR", "BRANCH", "TRIB"]

    static let abbreviations: [String: String] = [
        "CR": "Creek", "CK": "Creek",
        "BR": "Branch", "FK": "Fork", "TRIB": "Tributary",
        "NF": "North Fork", "SF": "South Fork", "EF": "East Fork", "WF": "West Fork", "MF": "Middle Fork",
        "LK": "Lake", "RES": "Reservoir", "CN": "Canal", "CNL": "Canal",
        "MTN": "Mountain", "MT": "Mount", "ST": "St.", "FT": "Fort", "PT": "Point",
        "SPGS": "Springs", "SPG": "Spring", "HBR": "Harbor", "JCT": "Junction",
        "BRG": "Bridge", "HWY": "Highway", "RD": "Road", "DIV": "Diversion",
        "NO": "No.",
    ]

    static let smallWords: Set<String> = ["of", "the", "and", "at", "near", "above", "below", "in", "on"]

    static let states: [String: String] = [
        "AL": "Alabama", "AK": "Alaska", "AZ": "Arizona", "AR": "Arkansas", "CA": "California",
        "CO": "Colorado", "CT": "Connecticut", "DE": "Delaware", "FL": "Florida", "GA": "Georgia",
        "HI": "Hawaii", "ID": "Idaho", "IL": "Illinois", "IN": "Indiana", "IA": "Iowa",
        "KS": "Kansas", "KY": "Kentucky", "LA": "Louisiana", "ME": "Maine", "MD": "Maryland",
        "MA": "Massachusetts", "MI": "Michigan", "MN": "Minnesota", "MS": "Mississippi", "MO": "Missouri",
        "MT": "Montana", "NE": "Nebraska", "NV": "Nevada", "NH": "New Hampshire", "NJ": "New Jersey",
        "NM": "New Mexico", "NY": "New York", "NC": "North Carolina", "ND": "North Dakota", "OH": "Ohio",
        "OK": "Oklahoma", "OR": "Oregon", "PA": "Pennsylvania", "RI": "Rhode Island", "SC": "South Carolina",
        "SD": "South Dakota", "TN": "Tennessee", "TX": "Texas", "UT": "Utah", "VT": "Vermont",
        "VA": "Virginia", "WA": "Washington", "WV": "West Virginia", "WI": "Wisconsin", "WY": "Wyoming",
        "DC": "District of Columbia", "PR": "Puerto Rico", "VI": "U.S. Virgin Islands", "GU": "Guam",
        "AS": "American Samoa", "MP": "Northern Mariana Islands",
    ]
}
