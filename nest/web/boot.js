window.addEventListener('flutter-first-frame', () => document.getElementById('boot')?.remove(), {once:true});
setTimeout(() => {
  const label = document.querySelector('#boot span');
  if (label) label.textContent = 'Still loading. Check the connection and refresh.';
}, 18000);
