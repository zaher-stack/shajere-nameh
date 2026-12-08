function sendChat(ev) {
  ev.preventDefault();
  var input = document.getElementById('chatmsg');
  var body = input.value.trim();
  if (!body) return false;
  var key = document.getElementById('msgs').dataset.key;
  fetch('/api/chat/' + key, {
    method: 'POST',
    headers: {'Content-Type': 'application/json'},
    body: JSON.stringify({body: body})
  }).then(function (r) {
    if (r.ok) { input.value = ''; pollChat(); }
  });
  return false;
}

function pollChat() {
  var box = document.getElementById('msgs');
  if (!box) return;
  var key = box.dataset.key;
  var last = box.dataset.last || 0;
  fetch('/api/chat/' + key + '?after=' + last).then(function (r) {
    return r.json();
  }).then(function (items) {
    items.forEach(function (m) {
      var d = document.createElement('div');
      d.className = 'msg';
      d.innerHTML = '<div class="msguser"></div><div class="msgbody"></div>';
      d.querySelector('.msguser').textContent = m.username;
      d.querySelector('.msgbody').textContent = m.body;
      box.appendChild(d);
      box.dataset.last = m.id;
      box.scrollTop = box.scrollHeight;
    });
    if (items.length) box.scrollTop = box.scrollHeight;
  }).catch(function () {});
}

document.addEventListener('DOMContentLoaded', function () {
  if (document.getElementById('msgs')) {
    var box = document.getElementById('msgs');
    var msgs = box.querySelectorAll('.msg');
    if (msgs.length) {
      box.scrollTop = box.scrollHeight;
    }
    setInterval(pollChat, 4000);
    pollChat();
  }
  if ('serviceWorker' in navigator) {
    navigator.serviceWorker.register('/static/sw.js').catch(function () {});
  }
});
