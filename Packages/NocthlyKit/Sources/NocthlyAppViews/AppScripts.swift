/// The scripts Nocthly puts in every page, on top of the bridge of NocthlyMCP.
///
/// WebKit draws menus, calendars, colour pickers and tooltips in windows of their own, which a screen capture sees
/// even when the panel is hidden from it. Nothing here is a security wall: that is the job of the policy, the headers
/// and the delegates of the web view.
enum AppScripts {
    static let controlsHandlerName = "nocthlyControls"

    /// In the page's own world, before anything else: takes away what would open a system window or ask for a
    /// permission of the Mac, so that well-made apps notice it is missing and adapt.
    static let lockdown = #"""
        (() => {
          const remove = (target, names) => {
            for (const name of target ? names : []) {
              try { delete target[name]; } catch {}
              if (name in target) {
                try { Object.defineProperty(target, name, { value: undefined }); } catch {}
              }
            }
          };
          const replace = (target, name, value) => {
            if (!target || !(name in target)) return;
            try { Object.defineProperty(target, name, { value }); } catch {}
          };
          remove(window, ["Notification", "webkitSpeechRecognition", "SpeechRecognition", "RTCPeerConnection",
            "webkitRTCPeerConnection", "PaymentRequest", "ApplePaySession", "PushManager"]);
          remove(window.Navigator?.prototype, ["geolocation", "mediaDevices", "getUserMedia", "webkitGetUserMedia",
            "serviceWorker", "share", "canShare", "credentials", "wakeLock"]);
          remove(window.Clipboard?.prototype, ["read", "readText"]);
          remove(window.Document?.prototype, ["requestStorageAccess", "webkitExitFullscreen"]);
          remove(window.Element?.prototype, ["requestFullscreen", "webkitRequestFullscreen", "webkitRequestFullScreen"]);
          remove(window.HTMLVideoElement?.prototype, ["requestPictureInPicture", "webkitSetPresentationMode",
            "webkitEnterFullscreen", "webkitEnterFullScreen"]);
          remove(window.HTMLMediaElement?.prototype, ["webkitShowPlaybackTargetPicker"]);

          const execute = window.Document?.prototype.execCommand;
          replace(window.Document?.prototype, "execCommand", function (command, ...rest) {
            return /paste/i.test(command) ? false : execute.call(this, command, ...rest);
          });
          const openPicker = function () { this.dispatchEvent(new Event("nocthly-picker", { bubbles: true })); };
          replace(window.HTMLSelectElement?.prototype, "showPicker", openPicker);
          replace(window.HTMLInputElement?.prototype, "showPicker", openPicker);
          replace(window, "print", () => {});
          replace(window, "open", url => {
            const link = document.createElement("a");
            link.href = String(url ?? "");
            link.hidden = true;
            document.documentElement.append(link);
            link.click();
            link.remove();
            return null;
          });
        })();
        """#

    /// In a world of its own, where the page cannot reach it: draws lists, colours and tooltips inside the page, and
    /// tells the app about links, clicks and sizes.
    static let controls = #"""
        (() => {
          const handler = window.webkit?.messageHandlers?.nocthlyControls;
          const post = message => handler?.postMessage(JSON.stringify(message));
          const origin = event => event.composedPath()[0];
          const swallow = event => { event.preventDefault(); event.stopImmediatePropagation(); };
          const listen = (name, action, options) => window.addEventListener(name, action, { capture: true, ...options });

          // Floating pieces. Closed shadow roots: the page can neither style nor read them.

          const style = `
            :host { all: initial; position: fixed; inset: auto; margin: 0; padding: 0; border: 0; background: none;
              overflow: visible; pointer-events: auto; z-index: 2147483647; color-scheme: dark;
              font: 400 13px/1.3 Geist, -apple-system, system-ui, sans-serif; -webkit-user-select: none; user-select: none; }
            .box { box-sizing: border-box; background: rgb(28, 28, 30); color: #fff; border: 1px solid rgba(255, 255, 255, .12);
              border-radius: 10px; box-shadow: 0 8px 28px rgba(0, 0, 0, .55); animation: appear .12s ease-out; }
            .list { padding: 4px; overflow-y: auto; overscroll-behavior: contain; }
            .colors { display: grid; grid-template-columns: repeat(8, 24px); gap: 4px; padding: 8px; }
            .row { display: flex; align-items: center; gap: 8px; min-height: 28px; padding: 4px 10px 4px 8px;
              box-sizing: border-box; border-radius: 6px; cursor: default; }
            .row span { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
            .row::before { content: ""; flex: none; width: 12px; text-align: center; }
            .row[aria-selected=true]::before { content: "✓"; }
            .loose .row::before { display: none; }
            .row.active { background: rgba(255, 255, 255, .13); }
            .row[aria-disabled=true] { opacity: .38; }
            .group { padding: 8px 10px 4px; font-size: 11px; font-weight: 600; color: rgba(255, 255, 255, .62); }
            .color { width: 24px; height: 24px; border-radius: 6px; border: 1px solid rgba(255, 255, 255, .2);
              box-sizing: border-box; }
            .color.active { outline: 2px solid #8b7cff; outline-offset: 1px; }
            .tip { padding: 4px 8px; font-size: 11px; max-width: 240px; pointer-events: none; }
            .quiet { position: absolute; width: 1px; height: 1px; overflow: hidden; clip-path: inset(50%); }
            @keyframes appear { from { opacity: 0; } }
            @media (prefers-reduced-motion: reduce) { .box { animation: none; } }`;

          const float = (near, className) => {
            const host = document.createElement("nocthly-float");
            const root = host.attachShadow({ mode: "closed" });
            const sheet = document.createElement("style");
            sheet.textContent = style;
            const box = document.createElement("div");
            box.className = "box " + className;
            root.append(sheet, box);
            // Inside an open dialog, because everything outside a modal one is inert.
            (near.closest?.("dialog[open]") ?? document.documentElement).append(host);
            try { host.popover = "manual"; host.showPopover(); } catch {}
            return { host, root, box, close: () => host.remove() };
          };

          const place = (piece, rect, gap = 4) => {
            const { innerWidth: width, innerHeight: height } = window;
            const size = piece.box.getBoundingClientRect();
            const below = rect.bottom + gap;
            const above = rect.top - gap - size.height;
            const top = below + size.height <= height - 4 ? below : above >= 4 ? above : height - 4 - size.height;
            piece.host.style.setProperty("top", Math.max(4, top) + "px", "important");
            piece.host.style.setProperty("left",
              Math.max(4, Math.min(rect.left, width - 4 - size.width)) + "px", "important");
          };

          // Lists

          let list = null;

          const closeList = () => {
            if (!list) return;
            list.close();
            list = null;
            post({ floating: 0 });
          };

          const layout = () => {
            const rect = list.near.getBoundingClientRect();
            list.box.style.minWidth = list.isGrid ? "" : Math.min(rect.width, window.innerWidth - 8) + "px";
            list.box.style.maxWidth = window.innerWidth - 8 + "px";
            list.box.style.maxHeight = Math.min(260, window.innerHeight - 8) + "px";
            place(list, rect);
          };

          const highlight = (index, scrolls = true) => {
            if (!list) return;
            list.rows[list.active]?.element.classList.remove("active");
            list.active = index;
            const row = list.rows[index];
            if (!row) return;
            row.element.classList.add("active");
            if (scrolls) row.element.scrollIntoView({ block: "nearest" });
            list.voice.textContent = row.label;
          };

          const step = (from, by) => {
            const rows = list.rows;
            for (let index = from + by; index >= 0 && index < rows.length; index += Math.sign(by) || 1) {
              if (!rows[index].isDisabled) return index;
            }
            return from;
          };

          const pick = index => {
            const open = list;
            const row = open?.rows[index];
            if (!row || row.isDisabled) return;
            closeList();
            open.onPick(row);
          };

          // rows: { label, value, isSelected, isDisabled, group, color }
          const openList = (near, rows, { onPick, isGrid = false, isLoose = false }) => {
            closeList();
            hideTip();
            if (!rows.length) return;
            const piece = float(near, isGrid ? "colors" : isLoose ? "list loose" : "list");
            piece.box.setAttribute("role", "listbox");
            const voice = document.createElement("div");
            voice.className = "quiet";
            voice.setAttribute("role", "status");
            piece.root.append(voice);
            list = { ...piece, near, rows, onPick, isGrid, isLoose, voice, active: -1, typed: "", typedAt: 0, isPressed: false };
            let group = null;
            rows.forEach((row, index) => {
              if (row.group && row.group !== group) {
                const title = document.createElement("div");
                title.className = "group";
                title.textContent = row.group;
                piece.box.append(title);
              }
              group = row.group;
              const element = document.createElement("div");
              element.className = isGrid ? "color" : "row";
              element.setAttribute("role", "option");
              element.setAttribute("aria-selected", String(!!row.isSelected));
              element.setAttribute("aria-label", row.label);
              if (row.isDisabled) element.setAttribute("aria-disabled", "true");
              if (isGrid) {
                element.style.background = row.color;
              } else {
                const text = document.createElement("span");
                text.textContent = row.label;
                element.append(text);
              }
              element.addEventListener("mousemove", () => {
                if (list) list.isPressed = true;
                if (!row.isDisabled && list?.active !== index) highlight(index, false);
              });
              element.addEventListener("mouseup", event => { if (event.button === 0 && list?.isPressed) pick(index); });
              element.addEventListener("click", event => { if (event.detail === 0) pick(index); });
              row.element = element;
              piece.box.append(element);
            });
            layout();
            const selected = rows.findIndex(row => row.isSelected && !row.isDisabled);
            if (selected >= 0 || !isLoose) highlight(selected >= 0 ? selected : step(-1, 1));
            // A short page can grow while the list is open.
            const wanted = near.getBoundingClientRect().bottom + 12 + Math.min(260, piece.box.scrollHeight + 2);
            if (wanted > window.innerHeight) post({ floating: Math.ceil(wanted) });
          };

          const typeAhead = key => {
            const now = Date.now();
            list.typed = now - list.typedAt < 900 ? list.typed + key.toLowerCase() : key.toLowerCase();
            list.typedAt = now;
            const matches = row => !row.isDisabled && row.label.trim().toLowerCase().startsWith(list.typed);
            const next = list.typed.length > 1 ? -1 : list.rows.findIndex((row, index) => index > list.active && matches(row));
            const index = next >= 0 ? next : list.rows.findIndex(matches);
            if (index >= 0) highlight(index);
          };

          const listKey = event => {
            const columns = list.isGrid ? 8 : 1;
            const last = list.rows.length - 1;
            switch (event.key) {
              case "ArrowDown": highlight(list.active < 0 ? step(-1, 1) : step(list.active, columns)); break;
              case "ArrowUp": highlight(step(Math.max(list.active, 0), -columns)); break;
              case "ArrowLeft": if (!list.isGrid) return false; highlight(step(list.active, -1)); break;
              case "ArrowRight": if (!list.isGrid) return false; highlight(step(list.active, 1)); break;
              case "PageDown": highlight(step(Math.min(list.active + 7, last - 1), 1)); break;
              case "PageUp": highlight(step(Math.max(list.active - 7, 1), -1)); break;
              case "Home": if (list.isLoose) return false; highlight(step(-1, 1)); break;
              case "End": if (list.isLoose) return false; highlight(step(last + 1, -1)); break;
              case "Escape": closeList(); break;
              case "Enter": if (list.active < 0) { closeList(); return false; } pick(list.active); break;
              case "Tab": closeList(); return false;
              case " ":
                if (list.isLoose) return false;
                if (list.typed && Date.now() - list.typedAt < 900) typeAhead(" "); else pick(list.active);
                break;
              default:
                if (list.isLoose || event.key.length !== 1 || event.metaKey || event.ctrlKey) return false;
                typeAhead(event.key);
            }
            return true;
          };

          const announce = element => {
            element.dispatchEvent(new Event("input", { bubbles: true, composed: true }));
            element.dispatchEvent(new Event("change", { bubbles: true }));
          };

          // Controls that WebKit would open in a window

          const isMenu = element =>
            element instanceof HTMLSelectElement && !element.multiple && element.size <= 1 && !element.matches(":disabled");
          const isInput = (element, ...types) =>
            element instanceof HTMLInputElement && types.includes(element.type) && !element.matches(":disabled");
          const isDate = element => isInput(element, "date", "datetime-local", "month", "week", "time");

          const openMenu = select => {
            const rows = [...select.options].flatMap((option, index) => {
              const group = option.parentElement instanceof HTMLOptGroupElement ? option.parentElement : null;
              if (option.hidden || group?.hidden || getComputedStyle(option).display === "none") return [];
              return [{ label: option.label || option.text, index, isSelected: index === select.selectedIndex,
                isDisabled: option.disabled || !!group?.disabled, group: group?.label }];
            });
            openList(select, rows, { onPick: row => {
              if (row.index === select.selectedIndex) return;
              select.selectedIndex = row.index;
              announce(select);
            } });
          };

          const colors = ["#ffffff", "#c7c7cc", "#8e8e93", "#48484a", "#1c1c1e", "#000000", "#8b7cff", "#5e5ce6",
            "#ff3b30", "#ff9500", "#ffcc00", "#34c759", "#00c7be", "#32ade6", "#007aff", "#af52de",
            "#ffb3ae", "#ffd9a8", "#fff0a8", "#b5ecc4", "#a8ebe8", "#b5e0f7", "#a8d1ff", "#e3bff5",
            "#8f1d17", "#8f5300", "#8f7200", "#1c6e31", "#006e69", "#1c6180", "#00448f", "#602c7a"];

          const openColors = input => openList(input,
            colors.map(color => ({ label: color, color, isSelected: color === input.value })),
            { isGrid: true, onPick: row => { input.value = row.color; announce(input); } });

          const suggestions = new WeakMap();

          const suggest = input => {
            const source = document.getElementById(suggestions.get(input));
            if (!source || input.matches(":disabled, :read-only")) return;
            const typed = input.value.trim().toLowerCase();
            const rows = [...source.querySelectorAll("option")]
              .map(option => ({ value: option.value, label: option.label || option.value }))
              .filter(row => row.value && (row.value + " " + row.label).toLowerCase().includes(typed)
                && row.value.toLowerCase() !== typed)
              .slice(0, 50);
            if (!rows.length) return closeList();
            openList(input, rows, { isLoose: true, onPick: row => { input.value = row.value; announce(input); } });
          };

          const openFor = element => {
            if (isMenu(element)) openMenu(element);
            else if (isInput(element, "color")) openColors(element);
            else if (suggestions.has(element)) suggest(element);
            else return false;
            return true;
          };

          listen("mousedown", event => {
            const element = origin(event);
            if (list && event.composedPath().includes(list.host)) { list.isPressed = true; event.preventDefault(); return; }
            const wasOpen = list?.near === element;
            closeList();
            hideTip();
            if (event.button !== 0) return;
            const select = event.composedPath().find(node => node instanceof HTMLSelectElement);
            if (!isMenu(select)) return;
            event.preventDefault();
            select.focus({ preventScroll: true });
            if (!wasOpen) openMenu(select);
          });

          listen("click", event => {
            const element = origin(event);
            if (isDate(element) || isInput(element, "file")) event.preventDefault();
            if (isInput(element, "color")) { event.preventDefault(); openColors(element); }
          });

          listen("keydown", event => {
            hideTip();
            if (list) { if (listKey(event)) swallow(event); return; }
            const element = origin(event);
            const opens = [" ", "Enter", "ArrowDown", "ArrowUp"].includes(event.key);
            if (isMenu(element) && opens) { swallow(event); openMenu(element); }
            // Space in a date opens the calendar; its fields are typed.
            else if (isDate(element) && event.key === " ") event.preventDefault();
            else if (event.key === "ArrowDown" && suggestions.has(element)) { event.preventDefault(); suggest(element); }
          });

          listen("input", event => {
            const element = origin(event);
            if (event.isTrusted && suggestions.has(element)) suggest(element);
          });
          listen("nocthly-picker", event => openFor(origin(event)));
          listen("scroll", event => { if (list && !event.composedPath().includes(list.host)) closeList(); hideTip(); });
          listen("resize", () => { if (list) layout(); });
          listen("blur", event => { if (event.target === window || event.target === list?.near) closeList(); });
          listen("dragstart", event => event.preventDefault());
          listen("contextmenu", event => event.preventDefault());

          // Text fields: no spelling bubbles and no autofill

          const quieten = element => {
            if (!(element instanceof Element)) return;
            const isText = element instanceof HTMLInputElement || element instanceof HTMLTextAreaElement;
            if (!isText && !element.isContentEditable) return;
            const wanted = { spellcheck: "false", autocorrect: "off", autocomplete: isText ? "off" : null, writingsuggestions: "false" };
            for (const [name, value] of Object.entries(wanted)) {
              if (value !== null && element.getAttribute(name) !== value) element.setAttribute(name, value);
            }
          };
          listen("focusin", event => quieten(origin(event)));

          const clean = root => {
            if (!(root instanceof Element)) return;
            const all = selector => [...(root.matches(selector) ? [root] : []), ...root.querySelectorAll(selector)];
            for (const input of all("input[list]")) {
              suggestions.set(input, input.getAttribute("list"));
              input.removeAttribute("list");
            }
            for (const frame of all("iframe, frame, object, embed")) frame.remove();
            for (const video of all("video")) { video.disablePictureInPicture = true; video.disableRemotePlayback = true; }
            for (const field of all("[autofocus]")) quieten(field);
          };
          new MutationObserver(changes => {
            for (const change of changes) {
              if (change.type === "attributes") clean(change.target);
              else change.addedNodes.forEach(clean);
            }
          }).observe(document, { childList: true, subtree: true, attributes: true, attributeFilter: ["list"] });
          clean(document.documentElement);

          // Tooltips

          let tip = null;
          let tipTimer = 0;
          let tipOwner = null;
          const hideTip = () => {
            clearTimeout(tipTimer);
            tip?.close();
            tip = null;
          };
          const titleOf = element => element?.getAttribute?.("title")
            ?? (element instanceof SVGElement ? element.querySelector(":scope > title")?.textContent : null);
          listen("mouseover", event => {
            const owner = event.composedPath().find(titleOf) ?? null;
            if (owner === tipOwner) return;
            hideTip();
            tipOwner = owner;
            const text = owner && titleOf(owner).trim();
            if (!text || list) return;
            tipTimer = setTimeout(() => {
              if (!owner.isConnected) return;
              tip = float(owner, "tip");
              tip.box.textContent = text.slice(0, 300);
              place(tip, owner.getBoundingClientRect(), 6);
            }, 600);
          });
          document.addEventListener("mouseleave", () => { tipOwner = null; hideTip(); });

          // What the app has to know

          let lastTouch = 0;
          const attend = event => {
            const now = Date.now();
            if (!event.isTrusted || now - lastTouch < 300) return;
            lastTouch = now;
            post({ attended: true });
          };
          listen("click", attend);
          listen("keydown", attend);

          // After the page had its say, so an app that opens its own links is asked about once.
          window.addEventListener("click", event => {
            const link = event.composedPath().find(node => node instanceof HTMLAnchorElement || node instanceof HTMLAreaElement);
            if (!link?.href || event.defaultPrevented) return;
            if (!["http:", "https:", "mailto:"].includes(link.protocol)) return;
            event.preventDefault();
            post({ link: link.href });
          });

          let scrolls = null;
          listen("mouseover", event => {
            const isInList = !!list && event.composedPath().includes(list.host);
            const scrollable = isInList || event.composedPath().some(node => {
              if (!(node instanceof Element) || node.scrollHeight <= node.clientHeight + 1) return false;
              if (node === document.documentElement || node === document.body) return false;
              return /auto|scroll|overlay/.test(getComputedStyle(node).overflowY);
            }) || document.documentElement.scrollHeight > window.innerHeight + 1;
            if (scrollable !== scrolls) post({ scrolls: scrolls = scrollable });
          }, { passive: true });

          const measure = () => {
            const body = document.body;
            if (!body) return;
            const bottom = body.getBoundingClientRect().bottom + window.scrollY + parseFloat(getComputedStyle(body).marginBottom || "0");
            if (bottom > 0) post({ content: Math.ceil(bottom) });
          };

          // The web view is not see-through. A page that is stands on the black of the panel or, when it was made for a
          // white background, with dark text on nothing, on white.
          const parts = color => (color.match(/[\d.]+/g) ?? []).map(Number);
          const isClear = element => parts(getComputedStyle(element).backgroundColor)[3] === 0
            && getComputedStyle(element).backgroundImage === "none";
          let isLight = false, placed = "";

          const stand = () => {
            const root = document.documentElement;
            if (!document.body || isLight) return;
            // Only what was put here: a page may write its own colour in the same place.
            if (placed && root.style.backgroundColor === placed) root.style.removeProperty("background-color");
            placed = "";
            const isBlack = getComputedStyle(root).backgroundColor === "rgb(0, 0, 0)";
            if (!isClear(document.body) || !(isBlack || isClear(root))) return;
            const [red = 255, green = 255, blue = 255] = parts(getComputedStyle(document.body).color);
            isLight = document.readyState === "complete" && 0.299 * red + 0.587 * green + 0.114 * blue <= 90;
            if (isLight) root.style.colorScheme = "light";
            if (!isLight && isBlack) return;
            root.style.setProperty("background-color", isLight ? "#fff" : "#000");
            placed = root.style.backgroundColor;
          };
          document.addEventListener("DOMContentLoaded", stand);

          window.addEventListener("load", () => {
            if (!document.body) return;
            stand();
            measure();
            let last = 0;
            new ResizeObserver(() => {
              stand();
              const height = Math.round(document.body.getBoundingClientRect().height);
              if (height !== last) { last = height; measure(); }
            }).observe(document.body);
          });
        })();
        """#
}
