const base = document.body.dataset.base || "";
const messagesEl = document.getElementById("messages");
const formEl = document.getElementById("chat-form");
const inputEl = document.getElementById("message-input");
const sendBtn = document.getElementById("send-btn");
const newChatBtn = document.getElementById("new-chat-btn");

function createSessionId() {
  const bytes = new Uint8Array(16);
  crypto.getRandomValues(bytes);
  return Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");
}

function getSessionId() {
  let id = sessionStorage.getItem("chatapp_session_id");
  if (!id) {
    id = createSessionId();
    sessionStorage.setItem("chatapp_session_id", id);
  }
  return id;
}

let sessionId = getSessionId();

function appendMessage(role, text) {
  const div = document.createElement("div");
  div.className = `msg ${role}`;
  div.textContent = text;
  messagesEl.appendChild(div);
  messagesEl.scrollTop = messagesEl.scrollHeight;
  return div;
}

async function loadHistory() {
  messagesEl.innerHTML = "";
  try {
    const resp = await fetch(`${base}/api/history/${encodeURIComponent(sessionId)}`);
    if (!resp.ok) return;
    const items = await resp.json();
    for (const item of items) {
      appendMessage(item.role, item.content);
    }
  } catch (err) {
    console.error("Failed to load history:", err);
  }
}

newChatBtn.addEventListener("click", () => {
  sessionId = createSessionId();
  sessionStorage.setItem("chatapp_session_id", sessionId);
  messagesEl.innerHTML = "";
  inputEl.focus();
});

formEl.addEventListener("submit", async (e) => {
  e.preventDefault();
  const message = inputEl.value.trim();
  if (!message) return;

  inputEl.value = "";
  inputEl.disabled = true;
  sendBtn.disabled = true;

  appendMessage("user", message);
  const replyEl = appendMessage("assistant", "...");

  try {
    const resp = await fetch(`${base}/api/chat`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ session_id: sessionId, message }),
    });

    if (!resp.ok) {
      const errData = await resp.json().catch(() => ({}));
      replyEl.className = "msg error";
      replyEl.textContent = errData.error || `Error (${resp.status})`;
      return;
    }

    replyEl.textContent = "";
    const reader = resp.body.getReader();
    const decoder = new TextDecoder();
    let buffer = "";

    while (true) {
      const { value, done } = await reader.read();
      if (done) break;
      buffer += decoder.decode(value, { stream: true });
      const lines = buffer.split("\n");
      buffer = lines.pop();

      for (const line of lines) {
        if (!line.trim()) continue;
        const event = JSON.parse(line);
        if (event.token) {
          replyEl.textContent += event.token;
          messagesEl.scrollTop = messagesEl.scrollHeight;
        } else if (event.error) {
          replyEl.className = "msg error";
          replyEl.textContent = event.error;
        }
      }
    }
  } catch (err) {
    replyEl.className = "msg error";
    replyEl.textContent = "Connection error to the server.";
    console.error(err);
  } finally {
    inputEl.disabled = false;
    sendBtn.disabled = false;
    inputEl.focus();
  }
});

loadHistory();
