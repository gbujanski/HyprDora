import QtQuick
import qs.config
import qs.components
import qs.services

// Online accounts: the signed-in ones with a way to sign out, and adding one by choosing a provider without an
// account and signing in through its own page in the browser.
Column {
    id: root

    property string chosen: ""
    // The chosen provider while it can still be added.
    readonly property var providerInfo: OnlineAccounts.available.find(p => p.value === chosen) ?? OnlineAccounts.available[0]
    readonly property string provider: providerInfo?.value ?? ""
    // Typed values by field key.
    property var values: ({})

    spacing: Theme.px(8)

    Repeater {
        model: OnlineAccounts.accounts

        ItemRow {
            id: account

            required property var modelData

            width: root.width
            icon: Icons.cloud
            title: OnlineAccounts.providers.find(p => p.value === modelData.provider)?.label ?? modelData.provider
            subtitle: `${modelData.login} · ${modelData.server.replace(/^https?:\/\//, "")}`
            highlighted: true
            interactive: false

            trailing: TextButton {
                anchors.verticalCenter: parent.verticalCenter
                text: I18n.t("accounts.signOut")
                active: !OnlineAccounts.removing
                onClicked: OnlineAccounts.remove(account.modelData)
            }
        }
    }

    Column {
        width: root.width
        spacing: root.spacing
        visible: OnlineAccounts.available.length > 0

        SectionTitle {
            topPadding: OnlineAccounts.accounts.length > 0 ? Theme.px(4) : 0
            text: I18n.t("accounts.add")
        }

        Dropdown {
            width: parent.width
            title: I18n.t("accounts.provider")
            options: OnlineAccounts.available.map(p => ({
                        value: p.value,
                        label: p.label
                    }))
            currentValue: root.provider
            onSelected: value => {
                root.chosen = value;
                root.values = {};
            }
        }

        Repeater {
            model: root.providerInfo?.fields ?? []

            Column {
                required property var modelData

                width: parent.width
                spacing: Theme.px(4)

                Label {
                    text: parent.modelData.label
                    color: Theme.muted
                    font.pixelSize: Theme.fontSizeSmall
                }

                TextField {
                    width: parent.width
                    placeholder: parent.modelData.placeholder
                    text: root.values[parent.modelData.key] ?? ""
                    onTextChanged: root.values = Object.assign({}, root.values, {
                        [parent.modelData.key]: text
                    })
                    onAccepted: OnlineAccounts.add(root.provider, root.values)
                }
            }
        }
    }

    ErrorBanner {
        width: root.width
        text: OnlineAccounts.refused === "" ? "" : I18n.t("accounts.refusedBody", {
            server: OnlineAccounts.refused
        })
    }

    ErrorBanner {
        width: root.width
        text: OnlineAccounts.error
    }

    Row {
        spacing: Theme.px(8)
        visible: OnlineAccounts.state === "" && OnlineAccounts.available.length > 0

        TextButton {
            text: I18n.t("accounts.signIn")
            primary: true
            onClicked: OnlineAccounts.add(root.provider, root.values)
        }
    }

    Row {
        width: root.width
        spacing: Theme.px(8)
        visible: OnlineAccounts.state !== ""

        Spinner {
            anchors.verticalCenter: parent.verticalCenter
            running: parent.visible
        }

        Label {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - Theme.px(120)
            text: {
                switch (OnlineAccounts.state) {
                case "waiting":
                    return I18n.t("accounts.waiting");
                case "saving":
                    return I18n.t("accounts.saving");
                default:
                    return I18n.t("accounts.starting");
                }
            }
            wrapMode: Text.WordWrap
        }

        TextButton {
            anchors.verticalCenter: parent.verticalCenter
            visible: OnlineAccounts.state !== "saving"
            text: I18n.t("common.cancel")
            onClicked: OnlineAccounts.cancel()
        }
    }
}
