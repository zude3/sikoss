import 'package:flutter/material.dart';

import '../../../data/repositories/auth_repository.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../view_models/login_view_model.dart';

class LoginPage extends StatefulWidget {
  const LoginPage(this.repository, {super.key});
  final AuthRepository repository;
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  late final vm = LoginViewModel(widget.repository);
  final form = GlobalKey<FormState>();
  final email = TextEditingController();
  final password = TextEditingController();
  final name = TextEditingController();
  bool register = false;
  bool masked = true;
  @override
  void dispose() {
    email.dispose();
    password.dispose();
    name.dispose();
    vm.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (form.currentState?.validate() != true) return;
    await vm.submit(
      email: email.text.trim(),
      password: password.text,
      name: register ? name.text.trim() : null,
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: ListenableBuilder(
        listenable: vm,
        builder: (context, _) => Form(
          key: form,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
            children: [
              const Brand(),
              const SizedBox(height: 22),
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.asset(
                  'assets/figma/d4364.png',
                  width: double.infinity,
                  height: 205,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(height: 22),
              Heading(
                register ? 'Daftar akun' : 'Selamat datang',
                subtitle: register
                    ? 'Buat akun penyewa untuk mengelola sewa di SiKos.'
                    : 'Masuk untuk mencari kos dan mengelola sewamu.',
              ),
              if (register) ...[
                TextFormField(
                  controller: name,
                  maxLength: 80,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'Nama lengkap'),
                  validator: (value) => (value?.trim().length ?? 0) < 2
                      ? 'Masukkan nama lengkap.'
                      : null,
                ),
                const SizedBox(height: 10),
              ],
              TextFormField(
                controller: email,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
                decoration: const InputDecoration(
                  labelText: 'Email',
                  hintText: 'nama@email.com',
                ),
                validator: (value) => (value ?? '').contains('@')
                    ? null
                    : 'Masukkan email yang valid.',
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: password,
                obscureText: masked,
                onFieldSubmitted: (_) => submit(),
                autofillHints: [
                  register ? AutofillHints.newPassword : AutofillHints.password,
                ],
                decoration: InputDecoration(
                  labelText: 'Kata sandi',
                  suffixIcon: IconButton(
                    tooltip: masked
                        ? 'Tampilkan kata sandi'
                        : 'Sembunyikan kata sandi',
                    onPressed: () => setState(() => masked = !masked),
                    icon: masked
                        ? const Glyph('05500', color: primary)
                        : const Icon(Icons.visibility_off_outlined),
                  ),
                ),
                validator: (value) => (value?.length ?? 0) < (register ? 8 : 1)
                    ? (register
                          ? 'Gunakan minimal 8 karakter.'
                          : 'Masukkan kata sandi.')
                    : null,
              ),
              if (vm.error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(vm.error!, style: const TextStyle(color: red)),
                ),
              const SizedBox(height: 15),
              SikosButton(
                register ? 'Buat Akun' : 'Masuk Sekarang',
                onPressed: submit,
                busy: vm.busy,
              ),
              TextButton(
                onPressed: vm.busy
                    ? null
                    : () => setState(() {
                        register = !register;
                        vm.error = null;
                      }),
                child: Text(
                  register
                      ? 'Sudah punya akun? Masuk'
                      : 'Belum punya akun? Daftar',
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class Brand extends StatelessWidget {
  const Brand({super.key});
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 33,
        height: 33,
        decoration: BoxDecoration(
          gradient: gradient,
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Center(
          child: Glyph('bdb79', size: 20, color: Colors.white),
        ),
      ),
      const SizedBox(width: 8),
      const Text(
        'SiKos',
        style: TextStyle(
          fontWeight: FontWeight.w800,
          fontSize: 22,
          color: primary,
        ),
      ),
    ],
  );
}
