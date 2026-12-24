// SPDX-License-Identifier: Apache-2.0

/// The product's name, bundle identifiers and repository. The only Swift source of truth for them.
///
/// `project.yml` holds the same values once, as `SIGHT_PRODUCT_NAME` and
/// `SIGHT_BUNDLE_ID_PREFIX`. A test keeps the two in step.
public enum SightProduct {
    /// The full product name, as shown in the menu bar menu and in About.
    public static let name = "16x Sight"

    /// The short name used in interface sentences ("Sight held this connection.").
    public static let shortName = "Sight"

    /// The prefix every bundle identifier in the product starts with.
    ///
    /// A working value until the first signed release (decision #13 in `docs/decisions.md`).
    public static let bundleIdentifierPrefix = "com.16xbrains.sight"

    /// The app's bundle identifier.
    public static let appBundleIdentifier = bundleIdentifierPrefix

    /// The address of the public repository, for the links to the source.
    public static let repository = "https://github.com/engrmnaveed/macSight16x"

    /// The page of the newest release, which the disk image is downloaded from.
    public static let downloadPage = repository + "/releases/latest"
}
