import multer from 'multer';
import { invalid, missing } from './errors.js';

function uploader(megabytes, files) {
  return multer({
    storage: multer.memoryStorage(),
    limits: { fileSize: megabytes * 1024 * 1024, files, fields: 12, fieldSize: 4096 },
  });
}

export const receivePhoto = uploader(5, 1).single('photo');
export const receiveReviewPhoto = uploader(3, 1).single('photo');
export const receiveComplaintPhotos = uploader(5, 3).array('photo', 3);

const png = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]);

export function photo(file, required = false, allowWebp = false) {
  const formats = allowWebp ? 'JPG, PNG, atau WebP' : 'JPG atau PNG';
  if (!file) {
    if (required) throw invalid('Tambahkan foto ' + formats + '.');
    return null;
  }
  const bytes = file.buffer;
  const isPng = bytes.length >= 33 && bytes.subarray(0, 8).equals(png);
  const isJpg = bytes.length >= 12 && bytes[0] === 255 && bytes[1] === 216 && bytes[2] === 255;
  const isWebp = allowWebp && bytes.length >= 20 && bytes.toString('ascii', 0, 4) === 'RIFF' &&
    bytes.toString('ascii', 8, 12) === 'WEBP' && ['VP8 ', 'VP8L', 'VP8X'].includes(bytes.toString('ascii', 12, 16));
  if (!isPng && !isJpg && !isWebp) throw invalid('Gunakan foto ' + formats + '.');
  const mime = isPng ? 'image/png' : isWebp ? 'image/webp' : 'image/jpeg';
  const name = file.originalname.split(/[\\/]/).at(-1).replace(/[\x00-\x1f\x7f]/g, '').slice(0, 150);
  return { bytes, mime, name: name || (isPng ? 'foto.png' : isWebp ? 'foto.webp' : 'foto.jpg') };
}

export function sendPhoto(res, row) {
  if (!row?.photo) throw missing('Foto tidak ditemukan.');
  res.set('Cache-Control', 'private, no-store').type(row.mime).send(row.photo);
}
