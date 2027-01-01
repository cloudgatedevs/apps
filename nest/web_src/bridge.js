// Sandbox app entry. Register the callback guard before loading Flutter.
import './reader.js';
import {takeProfilePhoto} from './profile-photo.js';
import {install} from './contract.js';

install();
globalThis.nestTakeProfilePhoto = takeProfilePhoto;
