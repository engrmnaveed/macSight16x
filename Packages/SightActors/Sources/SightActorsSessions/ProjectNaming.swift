// SPDX-License-Identifier: Apache-2.0

/// The rule for how projects are named on screen (decision #60 d).
///
/// A project shows its folder's name alone. When two projects shown together have the same name, each of them is shown
/// with one parent folder, so that a copy of a project in a temporary folder cannot pass for the project itself. Names
/// are compared as a person reads them: after the display function took out what draws nothing, and without regard to
/// letter case. Names that look alike but are spelled with different characters are not found: nothing here knows which
/// characters look alike.
public enum ProjectNaming {
    /// A label for each folder in `folders`. Pass the projects that are shown together: a name collides only with a
    /// name in this list.
    ///
    /// Only one parent is added, so two projects of one name under parents of one name are still shown alike. A name
    /// with nothing readable in it collides with every other such name.
    public static func labels(for folders: some Collection<ProjectFolder>) -> [ProjectFolder: ProjectLabel] {
        let distinct = Set(folders)
        var sharing: [String?: Int] = [:]
        for folder in distinct {
            sharing[collisionKey(of: folder), default: 0] += 1
        }
        var labels: [ProjectFolder: ProjectLabel] = [:]
        for folder in distinct {
            let collides = (sharing[collisionKey(of: folder)] ?? 0) > 1
            labels[folder] = ProjectLabel(name: folder.name, parent: collides ? folder.parentName : nil)
        }
        return labels
    }

    private static func collisionKey(of folder: ProjectFolder) -> String? {
        folder.name?.lowercased()
    }
}
