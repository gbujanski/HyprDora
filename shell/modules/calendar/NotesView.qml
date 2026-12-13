import QtQuick
import qs.config
import qs.components
import qs.services

// Quick notes, the calendar's notes tab: a search, the notes the last changed first, and a note opened in
// its place. An ordinary note opens for editing as plain text, with its Markdown a click away; Save keeps the
// change and Cancel drops it. Leaving a note with changes, to the list or by closing the calendar, asks whether to
// save them; where nobody can be asked, as when the session ends, what was typed stays as the note's draft, and
// the note itself as it was saved. A secret note
// keeps its text hidden: showing it asks for the account's password, it hides again 30 seconds after the
// last change and when the calendar closes, its changes then kept as its draft in the keyring, and copying
// it keeps it out of the clipboard history.
Item {
    id: content

    // The height the tab may take; a long list or note scrolls within it.
    property real maxHeight: Theme.px(400)

    // The note open, 0 for a new one not saved yet, or -1 for the list. A new note gets its place in the
    // database with its first draft; until it is saved its body is empty, which a saved ordinary note never
    // is, since saving it empty deletes it.
    property int openId: -1
    readonly property var note: Notes.notes.find(n => n.id === openId) ?? null
    readonly property bool secret: note?.secret ?? false
    property bool previewing: false
    // A secret note's text while shown, as it was shown, and as last kept in its draft; never kept once
    // hidden. Showing waits for the keyring.
    property bool revealed: false
    property bool reading: false
    property string secretText: ""
    property string secretShown: ""
    // null once the keyring did not take it, so the next moment tries again.
    property var secretKept: ""
    // A secret note being saved, which leaves for the list once the keyring has it, and whether the keyring
    // did not take a change.
    property bool saving: false
    property bool failed: false
    property bool asking: false
    property bool copied: false
    // Whether to save the changes is being asked, and what the answer lets go on, such as the calendar closing;
    // null for the list alone.
    property bool confirming: false
    property var leaving: null
    // Not to be changed now: being saved, or asked about.
    readonly property bool settling: saving || confirming
    // A save taking long, so the keyring is probably asking to be unlocked.
    property bool keyringWait: false
    // For Panels: whether closing would ask.
    readonly property bool holding: dirty && !saving
    // An ordinary note's text on its way to the keyring, not to be changed until it is there.
    readonly property bool converting: openId > 0 && Notes.converting.includes(openId)

    // Whether the open note differs from what is saved.
    readonly property bool dirty: {
        if (openId < 0)
            return false;
        if (secret)
            return note.draft !== null || titleField.text.trim() !== note.title || (revealed && secretText !== secretShown);
        return editor.text !== (note?.body ?? "");
    }

    readonly property var shown: {
        const q = search.text.trim().toLowerCase();
        return Notes.notes.filter(n => q === "" || n.title.toLowerCase().includes(q) || (n.body + "\n" + (n.draft ?? "")).toLowerCase().includes(q));
    }

    /**
     * Opens a note, its draft if it has one, or the list with -1. Whatever was open is left as it is.
     * @param {int} id  note
     */
    function open(id) {
        draftTimer.stop();
        hideTimer.stop();
        forget();
        confirming = false;
        leaving = null;
        previewing = false;
        copied = false;
        saving = false;
        failed = false;
        openId = id;
        noteFlick.contentY = 0;
        // Typing breaks a binding, so the fields are filled here.
        editor.text = note && !note.secret ? (note.draft ?? note.body) : "";
        titleField.text = note?.secret ? (note.draft ?? note.title) : "";
        if (id >= 0 && !secret) {
            Qt.callLater(() => {
                editor.forceActiveFocus();
                editor.cursorPosition = editor.length;
            });
        } else if (secret) {
            // Esc and Ctrl+S work before anything is clicked.
            content.forceActiveFocus();
        }
    }

    /**
     * Keeps what was typed as the open note's draft: an ordinary note's text, or drops its draft once the
     * text is as saved; a secret note's title and shown text, the text in the keyring.
     */
    function keepDraft() {
        draftTimer.stop();
        if (secret) {
            const textChanged = revealed && secretText !== secretKept;
            const title = titleField.text.trim();
            if (!saving && (textChanged || title !== (note.draft ?? note.title))) {
                Notes.saveSecretDraft(openId, title, textChanged ? secretText : null);
                secretKept = secretText;
            }
            return;
        }
        if (openId === 0) {
            if (editor.text.trim() === "")
                return;
            openId = Notes.create();
        }
        if (!note)
            return;
        // A new note emptied again goes, rather than staying as an empty note.
        if (note.body === "" && editor.text.trim() === "") {
            Notes.remove(openId);
            openId = 0;
        } else if (dirty) {
            Notes.saveDraft(openId, editor.text);
        } else if (note.draft !== null) {
            Notes.discardDraft(openId);
        }
    }

    /**
     * Saves the open note and leaves it; an ordinary note saved empty is deleted. A secret note
     * is left once the keyring has it, and stays open with its text if the keyring does not take it.
     */
    function save() {
        // While asked about, a secret hiding by itself may have its draft on the way, and not differ yet.
        if (!(dirty || confirming) || saving)
            return;
        confirming = false;
        if (secret) {
            draftTimer.stop();
            // The text stays until the keyring has it, as the save may wait for its unlocking and fail.
            hideTimer.stop();
            saving = true;
            failed = false;
            Notes.saveSecret(openId, titleField.text, revealed ? secretText : null);
            return;
        } else if (editor.text.trim() === "") {
            if (openId > 0)
                Notes.remove(openId);
        } else {
            Notes.save(openId > 0 ? openId : Notes.create(), editor.text);
        }
        leave();
    }

    /** Goes back to the list, then on to what waited for the open note. */
    function leave() {
        const then = leaving;
        open(-1);
        then?.();
    }

    /** Drops the open note's changes and its draft, and leaves it; a new note is not made. */
    function discard() {
        if (saving)
            return;
        draftTimer.stop();
        if (note && !note.secret && note.body === "")
            Notes.remove(openId);
        else
        // A secret's draft may be on its way to the keyring still, so its dropping is always asked for.
        if (secret || note?.draft != null)
            Notes.discardDraft(openId);
        leave();
    }

    /**
     * Asks whether to save the changes.
     * @param {function} then  what goes on after Save or Discard, or null for the list alone
     */
    function ask(then) {
        leaving = then;
        confirming = true;
        // Esc works whatever field had the keyboard.
        content.forceActiveFocus();
    }

    /** Closes the question and goes back to editing. */
    function resume() {
        confirming = false;
        leaving = null;
        if (revealed)
            secretEditor.forceActiveFocus();
        else if (!secret && !previewing)
            editor.forceActiveFocus();
        else
            content.forceActiveFocus();
    }

    /**
     * For Panels: holds back the calendar's closing while the open note has changes, and asks about them. A
     * save under way holds back the closing alone until it ends: waiting with the rest too, a keyring that does
     * not answer would keep every panel from opening.
     * @param {function} then  what to go on with
     * @param {bool} closes  whether the calendar only closes, with nothing to take its place
     * @returns {bool} whether it is held back
     */
    function holdBack(then, closes) {
        if (saving) {
            // What goes on now also replaces what waited for the save.
            leaving = closes ? then : null;
            return closes;
        }
        if (!holding && !confirming)
            return false;
        ask(then);
        return true;
    }

    /** Goes back to the list, asking first about changes not saved. */
    function cancel() {
        // A save under way is not to be undone halfway.
        if (saving)
            return;
        if (dirty)
            ask(null);
        else
            discard();
    }

    /** Esc in an open note: closes the question if it shows, otherwise cancels. */
    function stepBack() {
        if (confirming)
            resume();
        else
            cancel();
    }

    /**
     * Copies a shown secret's text, or a part of it, marked sensitive, and says so.
     * @param {string} text  what to copy
     */
    function copySelection(text) {
        Clipboard.copySecret(text);
        copied = true;
    }

    /** Forgets a shown secret. */
    function forget() {
        revealed = false;
        reading = false;
        secretText = "";
        secretShown = "";
        secretKept = "";
        secretEditor.text = "";
        secretFlick.contentY = 0;
        asking = false;
    }

    /**
     * Hides a secret note on its own, after a while or with the calendar. Its changes are kept as its draft,
     * the text in the keyring, or held by the service while the keyring does not take it: never dropped, nor
     * saved over the secret, before Save or Cancel says which.
     */
    function hide() {
        keepDraft();
        forget();
    }

    /** Shows the open secret note, asking for the password first unless it still counts. */
    function reveal() {
        if (!Notes.unlocked) {
            asking = true;
            Qt.callLater(() => password.focusInput());
            return;
        }
        asking = false;
        reading = true;
        Notes.readSecret(openId);
    }

    /**
     * Formats when a note last changed: the time today, the date otherwise.
     * @param {real} time  milliseconds since the epoch
     * @returns {string}
     */
    function when(time) {
        const date = new Date(time);
        const today = new Date().toDateString() === date.toDateString();
        return today ? I18n.time(date) : date.toLocaleString(I18n.locale, "d MMM yyyy");
    }

    implicitHeight: openId < 0 ? listView.implicitHeight : noteView.implicitHeight
    focus: true

    Keys.onEscapePressed: event => {
        if (content.openId >= 0)
            content.stepBack();
        else
            event.accepted = false;
    }
    Keys.onPressed: event => {
        if (content.openId >= 0 && event.matches(StandardKey.Save)) {
            event.accepted = true;
            content.save();
        }
    }

    Component.onCompleted: {
        Panels.keeper = content;
        Qt.callLater(() => search.focusInput());
    }
    // Closed without asking, what was typed stays as the note's draft.
    Component.onDestruction: {
        if (Panels.keeper === content)
            Panels.keeper = null;
        hide();
    }
    onSavingChanged: {
        if (!saving)
            keyringWait = false;
    }
    // A note made secret keeps its text in the keyring alone, and asks for a title of its own.
    onSecretChanged: {
        if (!secret)
            return;
        editor.text = "";
        if (converting)
            Qt.callLater(() => titleField.focusInput());
    }

    // A shown secret hides 30 seconds after it was shown or last changed.
    Timer {
        id: hideTimer
        interval: 30 * 1000
        onTriggered: content.hide()
    }

    Timer {
        interval: 500
        running: content.saving
        onTriggered: content.keyringWait = true
    }

    // A draft is kept a moment after typing stops, so a crash or a logout loses at most that moment; a
    // secret note's too, in the keyring.
    Timer {
        id: draftTimer
        interval: 600
        onTriggered: content.keepDraft()
    }

    Connections {
        target: Notes
        // Showing waits for the password, then reads the secret.
        function onUnlockedChanged() {
            if (Notes.unlocked && content.asking)
                content.reveal();
        }
        // Only the note that asked shows the text, and only while it waits for it.
        function onSecretRead(id, text) {
            if (id !== content.openId || !content.reading)
                return;
            content.reading = false;
            content.secretText = text;
            content.secretShown = text;
            // Text the keyring did not take is offered to it again on hiding.
            content.secretKept = Notes.isHeld(id) ? null : text;
            secretEditor.text = text;
            content.revealed = true;
            hideTimer.restart();
            secretEditor.forceActiveFocus();
        }
        function onSecretSaved(id) {
            if (id === content.openId && content.saving)
                content.leave();
        }
        // Ends only the waiting for the work that failed. While a save waits, its own end says what became of
        // the text.
        function onKeyringFailed(id, work) {
            if (id !== content.openId)
                return;
            if (work === "read") {
                content.reading = false;
            } else if (work === "save" && content.saving) {
                // Not for a save from before the note was closed and opened again.
                content.saving = false;
                // The prompt may have waited long, with nobody at the computer. The service holds the text, and
                // showing it asks for the password again.
                if (!Notes.unlocked)
                    content.forget();
                content.resume();
            }
            if (content.saving)
                return;
            content.failed = true;
            if (content.revealed) {
                content.secretKept = null;
                hideTimer.restart();
            }
        }
    }

    Column {
        id: listView

        width: parent.width
        visible: content.openId < 0
        spacing: Theme.px(8)

        Row {
            width: parent.width
            spacing: Theme.px(6)

            TextField {
                id: search
                width: parent.width - newButton.width - parent.spacing
                placeholder: I18n.t("notes.search")
                onAccepted: {
                    if (content.shown.length > 0)
                        content.open(content.shown[0].id);
                }
            }

            IconButton {
                id: newButton
                anchors.verticalCenter: parent.verticalCenter
                icon: Icons.plus
                tooltip: I18n.t("notes.new")
                onClicked: {
                    search.clear();
                    content.open(0);
                }
            }
        }

        EmptyState {
            visible: content.shown.length === 0
            width: parent.width
            text: Notes.notes.length === 0 ? I18n.t("notes.empty") : I18n.t("notes.noMatch")
        }

        ScrollArea {
            id: list
            width: parent.width
            height: Math.min(listColumn.implicitHeight, Math.max(Theme.px(120), content.maxHeight - Theme.px(60)))
            visible: content.shown.length > 0
            contentHeight: listColumn.implicitHeight

            Column {
                id: listColumn
                width: list.usableWidth
                spacing: Theme.px(2)

                Repeater {
                    model: content.shown

                    ItemRow {
                        required property var modelData
                        width: listColumn.width
                        icon: modelData.secret ? Icons.lock : Icons.note
                        iconColor: modelData.secret ? Theme.accent : Theme.foreground
                        // A new note not saved yet has only its draft to name it.
                        title: modelData.title || Notes.titleOf(modelData.draft ?? "") || I18n.t("notes.untitled")
                        subtitle: modelData.draft !== null ? I18n.t("notes.unsaved") : content.when(modelData.modified)
                        onClicked: content.open(modelData.id)
                    }
                }
            }
        }
    }

    Column {
        id: noteView

        width: parent.width
        visible: content.openId === 0 || content.note !== null
        spacing: Theme.px(8)

        Row {
            id: toolbar
            width: parent.width
            spacing: Theme.px(2)

            TextButton {
                id: cancelButton
                anchors.verticalCenter: parent.verticalCenter
                active: !content.settling
                text: I18n.t("common.cancel")
                onClicked: content.cancel()
            }

            Item {
                width: toolbar.width - cancelButton.width - saveButton.width - 3 * Theme.px(34) - toolbar.spacing * 5
                height: 1
            }

            // The Markdown to read, with its links; the text to edit again.
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                visible: !content.secret
                icon: Icons.eye(true)
                iconColor: content.previewing ? Theme.accent : Theme.muted
                tooltip: content.previewing ? I18n.t("notes.edit") : I18n.t("notes.preview")
                onClicked: {
                    // The preview lays the text out otherwise, so neither keeps the other's place.
                    content.previewing = !content.previewing;
                    noteFlick.contentY = 0;
                    if (!content.previewing) {
                        editor.forceActiveFocus();
                        noteFlick.ensureVisible(editor.cursorRectangle);
                    }
                }
            }

            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                visible: content.secret
                active: content.revealed
                icon: Icons.copy
                iconColor: content.copied ? Theme.accent : Theme.muted
                tooltip: I18n.t("notes.copy")
                onClicked: {
                    content.copySelection(content.secretText);
                }
            }

            // Either way the note's changes are saved first: an ordinary note becomes secret at once, a secret
            // one becomes ordinary once shown.
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                // Neither way for an empty note: an empty secret is no use, and an empty ordinary note is not kept.
                active: !content.converting && !content.settling && (content.secret ? content.revealed && content.secretText.trim() !== "" : editor.text.trim() !== "")
                icon: content.secret ? Icons.lockOpen : Icons.lock
                iconColor: Theme.muted
                tooltip: content.secret ? I18n.t("notes.makeOrdinary") : I18n.t("notes.makeSecret")
                onClicked: {
                    draftTimer.stop();
                    if (content.secret) {
                        // An ordinary note's title is its first line, so a title of its own becomes that line.
                        const title = titleField.text.trim();
                        const text = title !== "" && Notes.titleOf(content.secretText) !== title ? title + "\n" + content.secretText : content.secretText;
                        Notes.setSecret(content.openId, false, text);
                        editor.text = text;
                        content.forget();
                    } else {
                        const id = content.openId > 0 ? content.openId : Notes.create();
                        Notes.save(id, editor.text);
                        content.openId = id;
                        titleField.text = "";
                        Notes.setSecret(id, true, editor.text);
                    }
                }
            }

            DeleteButton {
                anchors.verticalCenter: parent.verticalCenter
                active: !content.settling
                label: I18n.t("notes.delete")
                onConfirmed: {
                    const id = content.openId;
                    content.open(-1);
                    if (id > 0)
                        Notes.remove(id);
                }
            }

            TextButton {
                id: saveButton
                anchors.verticalCenter: parent.verticalCenter
                primary: true
                active: content.dirty && !content.settling
                text: I18n.t("notes.save")
                onClicked: content.save()
            }
        }

        // A secret note's own title; an ordinary note's is its first line.
        TextField {
            id: titleField
            width: parent.width
            visible: content.secret
            enabled: !content.settling
            placeholder: I18n.t("notes.titlePlaceholder")
            // A field keeps Esc to itself.
            onCancelled: content.stepBack()
            onTextChanged: {
                if (!content.secret)
                    return;
                content.failed = false;
                draftTimer.restart();
            }
        }

        // An ordinary note: its text to edit, or its Markdown to read.
        Rectangle {
            width: parent.width
            height: Math.max(Theme.px(160), Math.min(Math.max(editor.implicitHeight, preview.implicitHeight) + Theme.px(20), content.maxHeight - Theme.px(60) - (confirmRow.visible ? confirmRow.height + noteView.spacing : 0)))
            visible: !content.secret
            radius: Theme.radius
            color: Theme.surface
            border.width: 1
            border.color: editor.activeFocus ? Theme.accent : Theme.surfaceHover

            ScrollArea {
                id: noteFlick
                markColor: Theme.surface
                roomForBar: true
                anchors {
                    fill: parent
                    margins: Theme.px(10)
                }
                contentHeight: content.previewing ? preview.implicitHeight : editor.implicitHeight

                TextEdit {
                    id: editor
                    width: noteFlick.usableWidth
                    visible: !content.previewing
                    readOnly: content.converting || content.confirming
                    wrapMode: TextEdit.Wrap
                    color: Theme.foreground
                    selectionColor: Theme.accent
                    selectedTextColor: Theme.accentText
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSize
                    onTextChanged: {
                        if (activeFocus)
                            draftTimer.restart();
                    }
                    onCursorRectangleChanged: {
                        if (activeFocus)
                            noteFlick.ensureVisible(cursorRectangle);
                    }
                }

                // Read-only rather than a label, so a part can be selected and copied with Ctrl+C. Its links stay
                // Qt's blue: a text edit has no link color, and Markdown links take the application's palette.
                TextEdit {
                    id: preview
                    width: noteFlick.usableWidth
                    visible: content.previewing
                    readOnly: true
                    selectByMouse: true
                    text: editor.text !== "" ? editor.text : I18n.t("notes.emptyNote")
                    color: editor.text !== "" ? Theme.foreground : Theme.muted
                    textFormat: editor.text !== "" ? TextEdit.MarkdownText : TextEdit.PlainText
                    wrapMode: TextEdit.Wrap
                    selectionColor: Theme.accent
                    selectedTextColor: Theme.accentText
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSize
                    onLinkActivated: link => Qt.openUrlExternally(link)

                    HoverHandler {
                        cursorShape: preview.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.IBeamCursor
                    }
                }
            }
        }

        // A secret note: hidden until shown, then its text to edit.
        Column {
            width: parent.width
            visible: content.secret
            spacing: Theme.px(8)

            Rectangle {
                width: parent.width
                height: Theme.px(80)
                visible: !content.revealed
                radius: Theme.radius
                color: Theme.surface

                Row {
                    anchors.centerIn: parent
                    spacing: Theme.px(10)

                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "••••••••"
                        color: Theme.muted
                    }

                    TextButton {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !content.asking
                        text: I18n.t("notes.show")
                        onClicked: content.reveal()
                    }
                }
            }

            // The account's password, as on the lock screen; it counts for five minutes.
            Column {
                width: parent.width
                visible: content.asking && !content.revealed
                spacing: Theme.px(6)

                TextField {
                    id: password
                    width: parent.width
                    secret: true
                    placeholder: I18n.t("notes.password")
                    onAccepted: {
                        Notes.unlock(text);
                        clear();
                    }
                    onCancelled: content.asking = false
                }

                Label {
                    visible: Notes.checkError !== "" && !Notes.checking
                    text: I18n.t("notes.wrongPassword")
                    color: Theme.error
                    font.pixelSize: Theme.fontSizeSmall
                }
            }

            Rectangle {
                width: parent.width
                height: Math.max(Theme.px(120), Math.min(secretEditor.implicitHeight + Theme.px(20), content.maxHeight - Theme.px(120) - (confirmRow.visible ? confirmRow.height + noteView.spacing : 0)))
                visible: content.revealed
                radius: Theme.radius
                color: Theme.surface
                border.width: 1
                border.color: secretEditor.activeFocus ? Theme.accent : Theme.surfaceHover

                ScrollArea {
                    id: secretFlick
                    markColor: Theme.surface
                    roomForBar: true
                    anchors {
                        fill: parent
                        margins: Theme.px(10)
                    }
                    contentHeight: secretEditor.implicitHeight

                    TextEdit {
                        id: secretEditor
                        width: secretFlick.usableWidth
                        readOnly: content.settling
                        wrapMode: TextEdit.Wrap
                        color: Theme.foreground
                        selectionColor: Theme.accent
                        selectedTextColor: Theme.accentText
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSize
                        // Input method hints are off so a secret never reaches their history.
                        inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                        // Copying and cutting go through the copy button's way, marked sensitive, rather than
                        // Qt's clipboard, which the clipboard history would keep.
                        Keys.onPressed: event => {
                            const copy = event.matches(StandardKey.Copy);
                            const cut = event.matches(StandardKey.Cut);
                            if (!copy && !cut)
                                return;
                            event.accepted = true;
                            if (selectedText === "")
                                return;
                            content.copySelection(selectedText);
                            if (cut && !readOnly)
                                remove(selectionStart, selectionEnd);
                        }
                        onCursorRectangleChanged: {
                            if (activeFocus)
                                secretFlick.ensureVisible(cursorRectangle);
                        }
                        onTextChanged: {
                            if (!activeFocus || text === content.secretText)
                                return;
                            content.secretText = text;
                            content.failed = false;
                            hideTimer.restart();
                            draftTimer.restart();
                        }
                    }
                }
            }

            Label {
                width: parent.width
                visible: content.copied
                text: I18n.t("notes.copied")
                color: Theme.muted
                font.pixelSize: Theme.fontSizeSmall
                wrapMode: Text.WordWrap
            }
        }

        // For a secret note, and for an ordinary one that was to become secret.
        Label {
            width: parent.width
            visible: content.failed
            text: I18n.t("notes.keyringFailed")
            color: Theme.error
            font.pixelSize: Theme.fontSizeSmall
            wrapMode: Text.WordWrap
        }

        // Asked on leaving a note with something not saved.
        Column {
            id: confirmRow
            width: parent.width
            visible: content.confirming
            spacing: Theme.px(6)

            Label {
                width: parent.width
                text: I18n.t("notes.saveQuestion")
                wrapMode: Text.WordWrap
            }

            Row {
                anchors.right: parent.right
                spacing: Theme.px(6)

                TextButton {
                    text: I18n.t("notes.discard")
                    onClicked: content.discard()
                }

                TextButton {
                    text: I18n.t("notes.keepEditing")
                    onClicked: content.resume()
                }

                TextButton {
                    primary: true
                    text: I18n.t("notes.save")
                    onClicked: content.save()
                }
            }
        }
    }
}
