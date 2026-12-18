import QtQuick
import Quickshell
import Quickshell.Io

// Install and remove pacman packages without a terminal.
// Root access comes from pkexec, so a polkit agent must be running (hyprpolkitagent or polkit-gnome).
Item {
    id: page

    property string mode: "search"        // "search" or "installed"
    property bool busy: false             // an install or remove is running
    property string message: ""           // result of the last install/remove
    property bool messageBad: false
    property string info: ""              // search status ("12 found")
    property string confirmName: ""       // remove button waiting for a second click
    property string lastError: ""
    property string currentName: ""
    property string currentVerb: ""
    property bool searchAgain: false
    property bool skipDesc: false
    property bool capped: false
    property var installedAll: []

    readonly property int maxResults: 40

    ListModel { id: results }

    // ---------- search ----------

    function escapeRegex(text) {
        return text.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")
    }

    function userSearch() {
        message = ""
        runSearch()
    }

    function runSearch() {
        confirmName = ""
        if (mode !== "search")
            return
        if (searchProc.running) {
            searchAgain = true
            return
        }

        results.clear()
        skipDesc = false
        capped = false

        var q = searchInput.text.trim()
        if (q.length < 2) {
            info = q.length === 0 ? "" : "Type at least 2 letters"
            return
        }

        info = "Searching..."
        searchProc.command = ["sh", "-c", 'pacman -Ss -- "$1" 2>/dev/null | head -n 300', "sh", escapeRegex(q)]
        searchProc.running = true
    }

    // pacman -Ss prints "repo/name version [installed]" and then an indented description
    function parseSearchLine(line) {
        if (line.length === 0)
            return

        if (line.charAt(0) === " ") {
            if (!skipDesc && results.count > 0)
                results.setProperty(results.count - 1, "desc", line.trim())
            return
        }

        if (results.count >= maxResults) {
            capped = true
            skipDesc = true
            return
        }

        var m = line.match(/^([^\/\s]+)\/(\S+)\s+(\S+)(.*)$/)
        if (!m)
            return

        skipDesc = false
        results.append({
            repo: m[1],
            name: m[2],
            version: m[3],
            installed: m[4].indexOf("[installed") >= 0,
            desc: ""
        })
    }

    Process {
        id: searchProc
        stdout: SplitParser { onRead: line => page.parseSearchLine(line) }
        onExited: {
            if (page.searchAgain) {
                page.searchAgain = false
                page.runSearch()
                return
            }
            if (results.count === 0)
                page.info = "Nothing found"
            else if (page.capped)
                page.info = "Showing the first " + page.maxResults + " matches. Try a more specific search."
            else
                page.info = results.count + (results.count === 1 ? " package" : " packages")
        }
    }

    // ---------- installed list ----------

    function loadInstalled() {
        if (installedProc.running)
            return
        installedAll = []
        info = "Loading..."
        installedProc.running = true
    }

    function applyFilter() {
        results.clear()
        var f = searchInput.text.trim().toLowerCase()
        for (var i = 0; i < installedAll.length; i++) {
            var p = installedAll[i]
            if (f === "" || p.name.toLowerCase().indexOf(f) >= 0)
                results.append({ repo: "local", name: p.name, version: p.version, installed: true, desc: "" })
        }
        info = ""
    }

    Process {
        id: installedProc
        command: ["pacman", "-Qe"]
        stdout: SplitParser {
            onRead: line => {
                var parts = line.trim().split(" ")
                if (parts.length >= 2)
                    page.installedAll.push({ name: parts[0], version: parts[1] })
            }
        }
        onExited: page.applyFilter()
    }

    function setMode(m) {
        if (busy)
            return
        mode = m
        confirmName = ""
        message = ""
        searchInput.text = ""
        results.clear()
        info = ""
        if (m === "installed")
            loadInstalled()
    }

    // ---------- install / remove ----------

    function act(verb, name) {
        if (busy)
            return
        busy = true
        confirmName = ""
        lastError = ""
        currentName = name
        currentVerb = verb
        messageBad = false
        message = (verb === "install" ? "Installing " : "Removing ") + name + "...  approve it in the password prompt"

        actionProc.command = verb === "install"
            ? ["pkexec", "pacman", "-S", "--noconfirm", "--needed", name]
            : ["pkexec", "pacman", "-Rs", "--noconfirm", name]
        actionProc.running = true
    }

    function noteLine(line) {
        var t = line.trim()
        if (t.length === 0)
            return
        if (t.indexOf("error") >= 0 || t.indexOf("Error") >= 0 || t.indexOf("failed") >= 0)
            lastError = t
    }

    function actionDone(code) {
        busy = false
        var done = currentVerb === "install" ? "Installed " : "Removed "

        if (code === 0) {
            messageBad = false
            message = done + currentName
        } else if (code === 126) {
            messageBad = true
            message = "Cancelled, nothing was changed"
        } else if (code === 127) {
            messageBad = true
            message = "Could not ask for your password. Is a polkit agent running?"
        } else {
            messageBad = true
            var hint = (lastError.indexOf("404") >= 0 || lastError.indexOf("retrieving") >= 0)
                ? "  The package list is out of date: run a full update on the Updates page first."
                : ""
            message = "Failed: " + (lastError !== "" ? lastError : "pacman exited with code " + code) + hint
        }

        if (mode === "installed")
            loadInstalled()
        else
            runSearch()
    }

    Process {
        id: actionProc
        stdout: SplitParser { onRead: line => page.noteLine(line) }
        stderr: SplitParser { onRead: line => page.noteLine(line) }
        onExited: code => page.actionDone(code)
    }

    onVisibleChanged: {
        if (visible) {
            if (mode === "installed" && installedAll.length === 0)
                loadInstalled()
            searchInput.forceActiveFocus()
        } else {
            confirmName = ""
        }
    }

    // ---------- layout ----------

    Row {
        id: top
        spacing: 8
        height: 36

        Btn {
            width: 84
            height: 36
            label: "Search"
            active: page.mode === "search"
            onClicked: page.setMode("search")
        }

        Btn {
            width: 96
            height: 36
            label: "Installed"
            active: page.mode === "installed"
            onClicked: page.setMode("installed")
        }

        Rectangle {
            width: page.width - 84 - 96 - 16
            height: 36
            radius: 8
            color: Theme.surface
            border.color: searchInput.activeFocus ? Theme.red : Theme.line
            border.width: 1

            TextInput {
                id: searchInput
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                verticalAlignment: TextInput.AlignVCenter
                clip: true
                color: Theme.paper
                selectionColor: Theme.redDim
                font.family: Theme.mono
                font.pixelSize: 13

                onTextChanged: {
                    page.message = ""
                    page.confirmName = ""
                    if (page.mode === "search") debounce.restart()
                    else page.applyFilter()
                }
                onAccepted: if (page.mode === "search") page.userSearch()

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: searchInput.text.length === 0
                    text: page.mode === "search" ? "Search packages, e.g. neovim" : "Filter your installed packages"
                    color: Theme.dim
                    font.family: Theme.ui
                    font.pixelSize: 13
                }
            }
        }
    }

    Timer {
        id: debounce
        interval: 450
        onTriggered: page.userSearch()
    }

    Text {
        id: statusText
        y: top.height + 10
        width: page.width
        elide: Text.ElideRight
        text: page.message !== "" ? page.message : page.info
        color: page.messageBad ? Theme.amber : Theme.grey
        font.family: Theme.ui
        font.pixelSize: 12
    }

    ListView {
        id: list
        y: top.height + 36
        width: page.width
        height: page.height - y
        clip: true
        spacing: 6
        boundsBehavior: Flickable.StopAtBounds
        model: results

        delegate: Rectangle {
            id: row
            required property string repo
            required property string name
            required property string version
            required property bool installed
            required property string desc

            width: ListView.view.width
            height: 58
            radius: 10
            color: Theme.surface
            border.color: Theme.line
            border.width: 1

            Column {
                x: 14
                width: parent.width - 14 - 110 - 14
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4

                Row {
                    spacing: 8

                    Text {
                        id: nameText
                        text: row.name
                        color: Theme.paper
                        font.family: Theme.mono
                        font.pixelSize: 13
                        font.bold: true
                    }

                    Text {
                        anchors.baseline: nameText.baseline
                        text: row.version
                        color: Theme.grey
                        font.family: Theme.mono
                        font.pixelSize: 11
                    }

                    Text {
                        anchors.baseline: nameText.baseline
                        visible: row.repo !== "local"
                        text: row.repo + (row.installed ? "  ·  installed" : "")
                        color: row.installed ? Theme.red : Theme.dim
                        font.family: Theme.ui
                        font.pixelSize: 11
                    }
                }

                Text {
                    visible: row.desc !== ""
                    width: parent.width
                    elide: Text.ElideRight
                    text: row.desc
                    color: Theme.grey
                    font.family: Theme.ui
                    font.pixelSize: 12
                }
            }

            Btn {
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                width: 96
                height: 30
                enabled: !page.busy
                opacity: enabled ? 1 : 0.4
                active: page.confirmName === row.name
                label: row.installed ? (active ? "Sure?" : "Remove") : "Install"
                onClicked: {
                    if (!row.installed) {
                        page.act("install", row.name)
                    } else if (page.confirmName === row.name) {
                        page.act("remove", row.name)
                    } else {
                        page.confirmName = row.name
                    }
                }
            }
        }

        Text {
            anchors.centerIn: parent
            width: parent.width - 60
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            visible: results.count === 0 && page.mode === "search" && searchInput.text.trim().length === 0
            text: "Type a package name to search the official repositories.\nNo terminal needed: your password is asked in a small prompt."
            color: Theme.dim
            font.family: Theme.ui
            font.pixelSize: 12
            lineHeight: 1.4
        }
    }
}
