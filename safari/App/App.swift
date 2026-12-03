// ZIRCON Safari companion: explains what the extension does and where Safari
// turns it on. Safari owns the enable state and site permissions; this app
// does not read or change them.
import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let w = UIWindow(frame: UIScreen.main.bounds)
        w.rootViewController = UINavigationController(rootViewController: InfoViewController(style: .insetGrouped))
        w.makeKeyAndVisible()
        window = w
        return true
    }
}

final class InfoViewController: UITableViewController {
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    private let sections: [(String, [String], String?)] = [
        ("Turn on", ["Settings › Safari › Extensions › ZIRCON Safari", "Allow it only on the sites you want fixed"],
         "Safari controls whether the extension runs and on which sites. Turning it off restores stock Safari."),
        ("What it does", ["Applies small, tested fixes to specific sites", "Runs locally; no network requests, analytics or accounts"],
         "It does not replace WebKit or change Safari's security. Pages that need a newer engine may still not work."),
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "ZIRCON Safari"
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "c")
    }
    override func numberOfSections(in tableView: UITableView) -> Int { sections.count + 1 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection s: Int) -> Int { s < sections.count ? sections[s].1.count : 1 }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection s: Int) -> String? { s < sections.count ? sections[s].0 : "About" }
    override func tableView(_ tableView: UITableView, titleForFooterInSection s: Int) -> String? { s < sections.count ? sections[s].2 : nil }
    override func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = tableView.dequeueReusableCell(withIdentifier: "c", for: ip)
        var conf = c.defaultContentConfiguration()
        conf.text = ip.section < sections.count ? sections[ip.section].1[ip.row] : "Version \(version)"
        conf.textProperties.numberOfLines = 0
        c.contentConfiguration = conf
        c.selectionStyle = .none
        return c
    }
}
