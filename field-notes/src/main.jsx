import React from 'react';
import { createRoot } from 'react-dom/client';
import { CloudgateAppProvider } from '@cloudgatedevs/cloudgate-app/react';
import { cloudgate, configured } from './services/cloudgate';
import { App } from './App';
import './styles.css';
import '@cloudgatedevs/cloudgate-app/styles.css';
createRoot(document.getElementById('root')).render(<CloudgateAppProvider client={cloudgate} enabled={configured}><App /></CloudgateAppProvider>);
