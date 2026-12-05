import { initializeApp } from 'firebase/app';
import { getAuth } from 'firebase/auth';
import { getFirestore } from 'firebase/firestore';
import { getFunctions } from 'firebase/functions';

const config = {
  apiKey: import.meta.env.VITE_FIREBASE_API_KEY || 'AIzaSyAqwf_eAxQTXyi2_SIyRQmZW6F4-bo9QlA',
  authDomain: import.meta.env.VITE_FIREBASE_AUTH_DOMAIN || 'barberly-1f089.firebaseapp.com',
  projectId: import.meta.env.VITE_FIREBASE_PROJECT_ID || 'barberly-1f089',
  storageBucket: 'barberly-1f089.firebasestorage.app',
  messagingSenderId: '244303330603',
  appId: import.meta.env.VITE_FIREBASE_APP_ID || '1:244303330603:web:d8ab53b06289ac2d4d196e',
};

export const configured = Boolean(config.apiKey && config.authDomain && config.projectId && config.appId);
const app = configured ? initializeApp(config) : null;
export const auth = app ? getAuth(app) : null;
export const db = app ? getFirestore(app) : null;
export const callableFunctions = app ? getFunctions(app, 'europe-west1') : null;
