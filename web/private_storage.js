'use strict';

window.ghostThreadDatabase = {
  lock: (task) => navigator.locks.request('ghostthread-hive', task),
  async key(encryptedStoreExists) {
    const db = await new Promise((resolve, reject) => {
      const request = indexedDB.open('ghostthread-keys', 1);
      request.onupgradeneeded = () => request.result.createObjectStore('keys');
      request.onerror = () => reject(request.error);
      request.onsuccess = () => resolve(request.result);
    });
    try {
      const record = await new Promise((resolve, reject) => {
        const request = db.transaction('keys').objectStore('keys').get('hive');
        request.onerror = () => reject(request.error);
        request.onsuccess = () => resolve(request.result);
      });
      if (record) {
        const raw = await crypto.subtle.decrypt(
          { name: 'AES-GCM', iv: record.iv }, record.wrapper, record.ciphertext
        );
        return btoa(String.fromCharCode(...new Uint8Array(raw)));
      }
      if (encryptedStoreExists) throw new Error('The encrypted store key is missing.');
      const wrapper = await crypto.subtle.generateKey(
        { name: 'AES-GCM', length: 256 }, false, ['encrypt', 'decrypt']
      );
      const raw = crypto.getRandomValues(new Uint8Array(32));
      const iv = crypto.getRandomValues(new Uint8Array(12));
      const ciphertext = await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, wrapper, raw);
      await new Promise((resolve, reject) => {
        const tx = db.transaction('keys', 'readwrite');
        tx.oncomplete = resolve;
        tx.onabort = () => reject(tx.error);
        tx.objectStore('keys').add({wrapper, iv, ciphertext}, 'hive');
      });
      return btoa(String.fromCharCode(...raw));
    } finally {
      db.close();
    }
  },
};
