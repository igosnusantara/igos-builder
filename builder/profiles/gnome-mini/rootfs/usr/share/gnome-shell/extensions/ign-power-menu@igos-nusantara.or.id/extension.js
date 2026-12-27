import GObject from 'gi://GObject';
import St from 'gi://St';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as PanelMenu from 'resource:///org/gnome/shell/ui/panelMenu.js';
import * as PopupMenu from 'resource:///org/gnome/shell/ui/popupMenu.js';
import * as SystemActions from 'resource:///org/gnome/shell/misc/systemActions.js';
import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';

const IgnPowerIndicator = GObject.registerClass(
class IgnPowerIndicator extends PanelMenu.Button {
    _init() {
        super._init(0.0, 'Power Menu');

        this._systemActions = SystemActions.getDefault();

        const icon = new St.Icon({
            icon_name: 'system-shutdown-symbolic',
            style_class: 'system-status-icon',
        });
        this.add_child(icon);

        this._suspendItem = this._addAction(
            'Suspend',
            'media-playback-pause-symbolic',
            () => this._systemActions.activateSuspend()
        );
        this._restartItem = this._addAction(
            'Restart…',
            'system-reboot-symbolic',
            () => this._systemActions.activateRestart()
        );
        this._powerOffItem = this._addAction(
            'Power Off…',
            'system-shutdown-symbolic',
            () => this._systemActions.activatePowerOff()
        );

        this.menu.addMenuItem(new PopupMenu.PopupSeparatorMenuItem());

        this._lockItem = this._addAction(
            'Lock Screen',
            'changes-prevent-symbolic',
            () => this._systemActions.activateLockScreen()
        );
        this._logoutItem = this._addAction(
            'Log Out…',
            'system-log-out-symbolic',
            () => this._systemActions.activateLogout()
        );

        this._menuOpenSignalId = this.menu.connect('open-state-changed', (_menu, isOpen) => {
            if (isOpen)
                this._syncSensitivity();
        });

        this._syncSensitivity();
    }

    _addAction(label, iconName, callback) {
        const item = new PopupMenu.PopupImageMenuItem(label, iconName);
        item.connect('activate', () => {
            this.menu.close();
            callback();
        });
        this.menu.addMenuItem(item);
        return item;
    }

    _syncSensitivity() {
        if (typeof this._systemActions.forceUpdate === 'function')
            this._systemActions.forceUpdate();

        this._suspendItem.visible = this._systemActions.canSuspend ?? true;
        this._restartItem.visible = this._systemActions.canRestart ?? true;
        this._powerOffItem.visible = this._systemActions.canPowerOff ?? true;
        this._lockItem.visible = this._systemActions.canLockScreen ?? true;
        this._logoutItem.visible = this._systemActions.canLogout ?? true;
    }

    destroy() {
        if (this._menuOpenSignalId) {
            this.menu.disconnect(this._menuOpenSignalId);
            this._menuOpenSignalId = 0;
        }
        super.destroy();
    }
});

export default class IgnPowerMenuExtension extends Extension {
    enable() {
        this._indicator = new IgnPowerIndicator();
        // index -1 places the icon at the very far right of the top panel
        Main.panel.addToStatusArea(this.uuid, this._indicator, -1, 'right');
    }

    disable() {
        if (this._indicator) {
            this._indicator.destroy();
            this._indicator = null;
        }
    }
}
