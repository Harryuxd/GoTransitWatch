(() => {
  const form = document.getElementById('waitlist-form');
  const status = document.getElementById('signup-status');
  const button = form.querySelector('button');
  let pending = false;
  form.addEventListener('submit', async (event) => {
    event.preventDefault();
    if (pending || !form.reportValidity()) return;
    pending = true;
    button.disabled = true;
    button.textContent = 'Joining…';
    form.setAttribute('aria-busy', 'true');
    status.textContent = '';
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 15000);
    try {
      const response = await fetch(form.action, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ email: form.email.value.trim(), website: form.website.value, consent: true }),
        signal: controller.signal,
      });
      const data = await response.json().catch(() => ({}));
      if (!response.ok || data.ok !== true) {
        const retry = response.status === 429 ? 'A few too many requests. Please wait a little and try again.' : 'We couldn’t save your spot just now. Please try again in a moment.';
        throw new Error(retry);
      }
      form.hidden = true;
      status.dataset.state = 'success';
      const heading = document.createElement('h2');
      heading.textContent = 'You’re on the list.';
      const message = document.createElement('p');
      message.textContent = 'Next stop: Android. We’ll email you when there’s launch news. Thanks for coming along for the ride.';
      status.replaceChildren(heading, message);
      status.tabIndex = -1;
      status.focus();
    } catch (error) {
      status.dataset.state = 'error';
      status.textContent = error.name === 'AbortError' ? 'That took a little too long. Please try again.' : error.message;
    } finally {
      clearTimeout(timeout);
      pending = false;
      button.disabled = false;
      button.innerHTML = 'Join the waitlist <span aria-hidden="true">→</span>';
      form.removeAttribute('aria-busy');
    }
  });
})();
