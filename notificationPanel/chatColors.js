.pragma library

// Notification Line and Notification Panel install independently. Both use
// the fields DMS keeps in history so a recalled line has the same colour.
function conversation(item) {
    if (!item)
        return "";
    const app = String(item.appName || "").trim().toLowerCase().replace(/ chat$/, "");
    if (!["matrix", "signal", "whatsapp", "dms chats"].includes(app) && item.appIcon !== "material:chat")
        return "";

    // Chat Manager writes "sender · room" for groups and adds " (N)" to
    // the newest message when several arrived while catching up.
    const title = String(item.summary || "").trim().replace(/ \(\d+\)$/, "");
    const split = title.indexOf(" · ");
    const name = (split < 0 ? title : title.slice(split + 3)).trim().toLowerCase();
    if (!name || (split < 0 && (name === app || name === app + " chat" || name === "chats")))
        return "";
    return app + (split < 0 ? "/chat/" : "/group/") + name;
}

function accent(item, surface) {
    const key = conversation(item);
    if (!key)
        return null;
    let hash = 2166136261;
    for (let i = 0; i < key.length; ++i)
        hash = Math.imul(hash ^ key.charCodeAt(i), 16777619);
    const hue = ((hash ^ (hash >>> 16)) >>> 0) % 360;
    const dark = surface.r * 0.299 + surface.g * 0.587 + surface.b * 0.114 < 0.5;
    return Qt.hsla(hue / 360, 0.72, dark ? 0.76 : 0.28, 1);
}
