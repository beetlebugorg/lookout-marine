//  StoreImport.swift — the one-time move out of UserDefaults.
//
//  Everything the shell keeps used to live in the defaults domain, under flat
//  keys. It lives in the core store now, in the groups every shell writes. This
//  copies what a mariner already has across, once, and then the defaults domain
//  is dead: nothing else in the shell reads it.
//
//  It runs before anything reads a setting. A launch that finds the store
//  already stamped does nothing, so the copy happens on the first launch after
//  the change and never again.

import Foundation

extension Store {
    /// Set once the copy has run. It lives in the view group because the view
    /// group is the one a store always ends up with.
    private static let stampGroup = Store.Group.view
    private static let stampKey = "imported"

    /// Copy what UserDefaults holds into this store, once.
    func importDefaults(_ defaults: UserDefaults = .standard) {
        if bool(Self.stampGroup, Self.stampKey) == true { return }

        // The pose, which was one dictionary.
        if let d = defaults.dictionary(forKey: "chart.view") {
            for (from, to) in [("lon", "lon"), ("lat", "lat"), ("zoom", "zoom"),
                               ("rotationDeg", "rotation_deg")] {
                if let v = d[from] as? Double { set(v, Store.Group.view, to) }
            }
        }

        // The mariner settings, which were another. Every key keeps its name.
        //
        // NSNumber before Bool, and a boolean told apart by its CFTypeID. Every
        // number in a plist bridges to NSNumber, and `as? Bool` succeeds on all
        // of them, so the whole mariner arrived as "true" and "false". The
        // engine reads its numbers with parseFloat, which failed on those, and
        // the tri-state soundings key then fell back to 0: spot soundings off
        // on every launch, with the settings pane reading Always on.
        if let d = defaults.dictionary(forKey: "mariner.v1") {
            for (k, v) in d {
                if let s = v as? String {
                    set(s, Store.Group.mariner, k)
                } else if let n = v as? NSNumber {
                    if CFGetTypeID(n) == CFBooleanGetTypeID() {
                        set(n.boolValue, Store.Group.mariner, k)
                    } else {
                        set(n.doubleValue, Store.Group.mariner, k)
                    }
                }
            }
        }

        copyList(defaults, "lookout.recents", Store.Group.recents, "paths")
        copyList(defaults, "lookout.rastercharts", Store.Group.raster, "paths")
        copyList(defaults, "lookout.rastercharts.off", Store.Group.raster, "off")
        copyList(defaults, "lookout.rastercharts.hidden", Store.Group.raster, "hidden")
        copyFlag(defaults, "lookout.chart.hidden", Store.Group.raster, "chart_hidden")
        copyList(defaults, "lookout.chartsets", Store.Group.chartsets, "paths")
        copyList(defaults, "lookout.chartsets.off", Store.Group.chartsets, "off")

        importPluginConfigs(defaults)
        seedChartSets(defaults)

        // The stamp goes down only once the copy is done, so a launch killed
        // partway through finds no stamp and copies again, rather than find the
        // store stamped with a mariner's settings half missing. The store can
        // write partway through a long copy, so what holds is only this: the
        // stamp never reaches the disk before the copy it marks.
        set(true, Self.stampGroup, Self.stampKey)
    }

    /// The sets a mariner had before there was a set list.
    ///
    /// With NO list, the paths they last OPENED become their sets: without it
    /// their charts are simply gone at the next launch, with the folder still
    /// on disk and the app showing the first-run page.
    ///
    /// With a list, only the raster charts they added by hand join it, and
    /// only once. There is one list, so a picture is a set like any other.
    ///
    /// The paths are not filtered. A scan decides what is a chart, so an entry
    /// that was never a chart library, or has since been deleted, drops out on
    /// its own the first time the list is built.
    private func seedChartSets(_ d: UserDefaults) {
        let group = Store.Group.chartsets
        let migrated = "raster_migrated"
        if has(group, "paths") {
            let saved = strings(group, "paths")
            let missing = legacyRasterFolders().filter { !saved.contains($0) }
            guard !missing.isEmpty, bool(group, migrated) != true else { return }
            // The mark goes after the list, so a stop between the two leaves no
            // mark and the list comes again on the next launch.
            set(saved + missing, group, "paths")
            set(true, group, migrated)
            return
        }
        let legacy = (d.stringArray(forKey: "lookout.recents") ?? []) + legacyRasterFolders()
        if !legacy.isEmpty { set(legacy, group, "paths") }
        set(true, group, migrated)
    }

    /// Raster charts added before sets existed, as the folders they live in. A
    /// picture the mariner added by hand is a set like any other.
    private func legacyRasterFolders() -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for f in strings(Store.Group.raster, "paths")
        where FileManager.default.fileExists(atPath: f) {
            // Never anything Lookout prepared. Those already belong to the set
            // they were made from, and each one sits in a directory of its own
            // name: a folder of 900 sheets would otherwise arrive as 900 sets.
            if ChartBake.isDerived(f) { continue }
            let dir = (f as NSString).deletingLastPathComponent
            if dir.isEmpty || seen.contains(dir) { continue }
            seen.insert(dir)
            out.append(dir)
        }
        return out
    }

    private func copyList(_ d: UserDefaults, _ from: String, _ group: String, _ key: String) {
        guard let v = d.stringArray(forKey: from), !v.isEmpty else { return }
        set(v, group, key)
    }

    private func copyFlag(_ d: UserDefaults, _ from: String, _ group: String, _ key: String) {
        guard d.object(forKey: from) != nil else { return }
        set(d.bool(forKey: from), group, key)
    }

    /// The plugin settings were two dictionaries: the field values by plugin
    /// and field key, and the list rows by plugin and list key. The store keeps
    /// one config object per plugin now, so the two are joined back into the
    /// object the plugin was handed.
    private func importPluginConfigs(_ d: UserDefaults) {
        let fields = d.dictionary(forKey: "plugins.v1") ?? [:]
        let lists = d.dictionary(forKey: "plugins.lists.v1") ?? [:]
        var ids = Set(fields.keys)
        ids.formUnion(lists.keys)
        for id in ids.sorted() {
            var body: [String] = []
            if let one = fields[id] as? [String: Double] {
                for k in one.keys.sorted() { body.append("\"\(k)\":\(one[k]!)") }
            }
            if let rows = lists[id] as? [String: String] {
                for k in rows.keys.sorted() { body.append("\"\(k)\":\(rows[k]!)") }
            }
            if body.isEmpty { continue }
            set("{" + body.joined(separator: ",") + "}", Store.Group.plugins, id)
        }
    }
}
