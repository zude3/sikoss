import { createPool, one, sql, transaction } from './index.js';
import { config } from '../config.js';
import { addDays, addMonths, today } from '../modules/booking/calendar.js';
import { hashPassword } from '../modules/auth/password.js';
import { ensureBills } from '../modules/billing/routes.js';

const cfg = config();
if (!cfg.demo) throw new Error('Seed hanya dapat dijalankan saat DEMO_DATA=true.');
const db = createPool();
const current = today(cfg.timeZone);
const areaNames = ['Seturan', 'Gejayan', 'Condongcatur', 'Babarsari', 'Caturtunggal'];
const starterNames = ['Kos Sela Seturan', 'Paviliun Taman', 'Kos Pojok Utara', 'Kos Teras Sore', 'Kos Cendana'];
try {
  await transaction(db, async conn => {
    for (let index = 0; index < 100; index++) {
      const kosId = 1001 + index;
      const area = areaNames[index % areaNames.length];
      const name = starterNames[index] ?? ('Kos Demo ' + area + ' ' + (index + 1));
      const price = index === 0 ? 1650000 : 900000 + (index % 12) * 125000;
      const facilities = index % 2 === 0 ? ['Wi-Fi', 'AC', 'Kamar mandi dalam', 'Parkir'] : ['Wi-Fi', 'Dapur bersama', 'Parkir'];
      const photos = index % 2 === 0 ? ['70d2d.png', 'd4364.png'] : ['9daf5.png'];
      await sql(conn, `INSERT INTO kos (id,nama,alamat,deskripsi,lat,lng,nama_pemilik,kontak_pemilik,bank,nomor_rekening)
        VALUES (?,?,?,?,?,?,?,?,?,?) ON DUPLICATE KEY UPDATE id=id`, [
        kosId, name, area + ', Sleman', 'Kos demo dengan fasilitas bersama di sekitar kampus.',
        -7.773 + (index % 10) * 0.0018, 110.416 + (index % 11) * 0.0016,
        'Pemilik Demo', '080000000000', 'Bank Demo', '0000000000',
      ]);
      const roomId = kosId + 1000;
      await sql(conn, "INSERT INTO kamar (id,kos_id,nomor,harga) VALUES (?,?, 'A01',?) ON DUPLICATE KEY UPDATE id=id",
        [roomId, kosId, price]);
      if (index !== 2) {
        await sql(conn, "INSERT INTO kamar (id,kos_id,nomor,harga) VALUES (?,?, 'A02',?) ON DUPLICATE KEY UPDATE id=id",
          [roomId + 10000, kosId, price]);
      }
      for (const facility of facilities) {
        await sql(conn, 'INSERT INTO fasilitas (nama) VALUES (?) ON DUPLICATE KEY UPDATE id=id', [facility]);
        const row = await one(conn, 'SELECT id FROM fasilitas WHERE nama=?', [facility]);
        await sql(conn, 'INSERT INTO kos_fasilitas (kos_id,fasilitas_id) VALUES (?,?) ON DUPLICATE KEY UPDATE kos_id=kos_id', [kosId, row.id]);
      }
      for (const [index, path] of photos.entries()) {
        if (await one(conn, 'SELECT id FROM kos_foto WHERE kos_id=? AND path=?', [kosId, path])) continue;
        await sql(conn, 'INSERT INTO kos_foto (kos_id,path,urutan) VALUES (?,?,?)', [kosId, path, index + 1]);
      }
    }
    const hash = await hashPassword('SiKos-Demo-2026');
    for (const [name, email] of [['Raka Demo', 'raka@sikos.test'], ['Dinda Demo', 'dinda@sikos.test']]) {
      await sql(conn, 'INSERT INTO users (nama,email,password_hash) VALUES (?,?,?) ON DUPLICATE KEY UPDATE id=id', [name, email, hash]);
    }
    const raka = await one(conn, 'SELECT id FROM users WHERE email=?', ['raka@sikos.test']);
    for (const fixture of [
      { id: 900001, room: 2001, start: addDays(current, -3), months: 2, price: 1650000 },
      { id: 900002, room: 2002, start: addDays(addMonths(current, -1), -3), months: 1, price: 1025000 },
    ]) {
      const endsOn = addMonths(fixture.start, fixture.months);
      await sql(conn, `INSERT INTO booking (id,user_id,kamar_id,tgl_mulai,tgl_selesai,durasi_bulan,status)
        VALUES (?,?,?,?,?,?,'disetujui') ON DUPLICATE KEY UPDATE id=id`,
        [fixture.id, raka.id, fixture.room, fixture.start, endsOn, fixture.months]);
      const booking = await one(conn, `SELECT b.id,b.tgl_mulai AS starts_on,b.durasi_bulan AS months,r.harga AS monthly_price
        FROM booking b JOIN kamar r ON r.id=b.kamar_id WHERE b.id=? AND b.user_id=? AND b.status='disetujui'`, [fixture.id, raka.id]);
      if (!booking) continue;
      await sql(conn, 'INSERT INTO booking_modul2 (booking_id,user_id,monthly_price,history) VALUES (?,?,?,CAST(? AS JSON)) ON DUPLICATE KEY UPDATE booking_id=booking_id',
        [fixture.id, raka.id, fixture.price, JSON.stringify([{ at: new Date().toISOString(), kind: 'approved', note: 'Data demo' }])]);
      await ensureBills(conn, { ...booking, monthly_price: fixture.price }, current);
    }
  });
  console.log('Data demo siap: 100 kos dan dua akun @sikos.test.');
} finally {
  await db.end();
}
