import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_preferences.dart';
import 'design_system.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({
    super.key,
    required this.preferences,
    required this.onStatements,
    required this.onExport,
    required this.onRestore,
    required this.onCheckUpdate,
    required this.onEnableNotices,
  });

  final AppPreferences preferences;
  final VoidCallback onStatements;
  final VoidCallback onExport;
  final VoidCallback onRestore;
  final VoidCallback onCheckUpdate;
  final VoidCallback onEnableNotices;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  static const _channel = MethodChannel('gastos/profile');
  late final Future<String> _version = _loadVersion();

  Future<String> _loadVersion() async {
    try {
      return await _channel.invokeMethod<String>('appVersion') ??
          'Versão local';
    } on PlatformException {
      return 'Versão local';
    } on MissingPluginException {
      return 'Versão local';
    }
  }

  Future<void> _editName() async {
    var editedName = widget.preferences.name;
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Como quer ser chamada?'),
        content: TextFormField(
          initialValue: editedName,
          autofocus: true,
          maxLength: 40,
          autocorrect: false,
          enableSuggestions: false,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Nome de perfil'),
          onChanged: (value) => editedName = value,
          onFieldSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, editedName),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    if (name != null) await _save(() => widget.preferences.update(name: name));
  }

  Future<void> _chooseAvatar() async {
    var avatar = widget.preferences.avatar;
    var customPath = widget.preferences.customAvatarPath;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: false,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Container(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(30),
                ),
              ),
              padding: const EdgeInsets.fromLTRB(24, 18, 24, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.outlineVariant,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  const SizedBox(height: 24),
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Escolher avatar',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Selecione um desenho ou use uma foto sua.'),
                  ),
                  const SizedBox(height: 24),
                  _AvatarImage(
                    avatar: avatar,
                    customPath: customPath,
                    size: 112,
                    selected: true,
                  ),
                  const SizedBox(height: 24),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 12,
                    runSpacing: 12,
                    children: List.generate(
                      4,
                      (index) => Semantics(
                        label: const [
                          'Avatar gato',
                          'Avatar raposa',
                          'Avatar coruja',
                          'Avatar coelho',
                        ][index],
                        button: true,
                        selected: customPath == null && avatar == index,
                        child: InkWell(
                          onTap: () => setSheetState(() {
                            avatar = index;
                            customPath = null;
                          }),
                          borderRadius: BorderRadius.circular(100),
                          child: _AvatarImage(
                            avatar: index,
                            size: 64,
                            selected: customPath == null && avatar == index,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  OutlinedButton.icon(
                    onPressed: () async {
                      try {
                        final path = await _channel.invokeMethod<String>(
                          'pickPhoto',
                        );
                        if (sheetContext.mounted &&
                            path != null &&
                            path.isNotEmpty) {
                          setSheetState(() => customPath = path);
                        }
                      } on PlatformException catch (error) {
                        if (sheetContext.mounted) {
                          ScaffoldMessenger.of(sheetContext).showSnackBar(
                            SnackBar(
                              content: Text(
                                error.message ??
                                    'Não foi possível abrir as fotos.',
                              ),
                            ),
                          );
                        }
                      } on MissingPluginException {
                        if (sheetContext.mounted) {
                          ScaffoldMessenger.of(sheetContext).showSnackBar(
                            const SnackBar(
                              content: Text('Seletor de fotos indisponível.'),
                            ),
                          );
                        }
                      }
                    },
                    icon: const NeoIcon(NeoSymbol.photo, size: 19),
                    label: const Text('Escolher uma foto'),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(sheetContext, true),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(vertical: 13),
                        child: Text('Salvar avatar'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (saved == true && mounted) {
      await _save(
        () => widget.preferences.update(
          avatar: avatar,
          customAvatarPath: customPath,
          clearCustomAvatar: customPath == null,
        ),
      );
    }
  }

  Future<void> _save(Future<void> Function() action) async {
    try {
      await action();
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is FormatException
                ? error.message.toString()
                : 'Não foi possível salvar a preferência. Tente novamente.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: widget.preferences,
      builder: (context, _) => CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(22, 26, 22, 32),
            sliver: SliverList.list(
              children: [
                _ProfileCard(
                  child: Row(
                    children: [
                      InkWell(
                        onTap: _chooseAvatar,
                        customBorder: const CircleBorder(),
                        child: ProfileAvatar(
                          preferences: widget.preferences,
                          size: 76,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.preferences.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 21,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            TextButton(
                              onPressed: _chooseAvatar,
                              child: const Text('Trocar avatar'),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Editar perfil',
                        onPressed: _editName,
                        icon: const NeoIcon(NeoSymbol.edit, size: 21),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _ProfileCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const _SectionTitle(
                        icon: NeoSymbol.moon,
                        title: 'Aparência',
                      ),
                      const SizedBox(height: 16),
                      SegmentedButton<ThemeMode>(
                        showSelectedIcon: false,
                        style: const ButtonStyle(
                          padding: WidgetStatePropertyAll(
                            EdgeInsets.symmetric(horizontal: 8),
                          ),
                          textStyle: WidgetStatePropertyAll(
                            TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        segments: const [
                          ButtonSegment(
                            value: ThemeMode.dark,
                            label: Text('Escuro', maxLines: 1),
                          ),
                          ButtonSegment(
                            value: ThemeMode.light,
                            label: Text('Claro', maxLines: 1),
                          ),
                          ButtonSegment(
                            value: ThemeMode.system,
                            label: Text('Sistema', maxLines: 1),
                          ),
                        ],
                        selected: {widget.preferences.themeMode},
                        onSelectionChanged: (value) => _save(
                          () =>
                              widget.preferences.update(themeMode: value.first),
                        ),
                      ),
                      const SizedBox(height: 12),
                      _PreferenceSwitch(
                        icon: NeoSymbol.sound,
                        title: 'Sons',
                        subtitle: 'Sons sutis nas ações',
                        value: widget.preferences.sounds,
                        onChanged: (value) => _save(
                          () => widget.preferences.update(sounds: value),
                        ),
                      ),
                      _PreferenceSwitch(
                        icon: NeoSymbol.vibration,
                        title: 'Vibração',
                        subtitle: 'Resposta tátil ao tocar',
                        value: widget.preferences.haptics,
                        onChanged: (value) => _save(
                          () => widget.preferences.update(haptics: value),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _ProfileCard(
                  child: Column(
                    children: [
                      _ProfileAction(
                        icon: NeoSymbol.download,
                        title: 'Extratos',
                        subtitle: 'Ver e importar movimentações',
                        onTap: widget.onStatements,
                      ),
                      const _CardDivider(),
                      _ProfileAction(
                        icon: NeoSymbol.upload,
                        title: 'Exportar cópia local',
                        subtitle: 'Guardar uma cópia dos seus dados',
                        onTap: widget.onExport,
                      ),
                      const _CardDivider(),
                      _ProfileAction(
                        icon: NeoSymbol.download,
                        title: 'Restaurar cópia',
                        subtitle: 'Recuperar seus dados neste aparelho',
                        onTap: widget.onRestore,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _ProfileCard(
                  child: Column(
                    children: [
                      _ProfileAction(
                        icon: NeoSymbol.check,
                        title: 'Verificar atualizações',
                        subtitle: 'Conferir se há uma versão nova',
                        onTap: widget.onCheckUpdate,
                      ),
                      const _CardDivider(),
                      _ProfileAction(
                        icon: NeoSymbol.shield,
                        title: 'Avisos de atualização',
                        subtitle: 'Permitir notificações neste aparelho',
                        onTap: widget.onEnableNotices,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _ProfileCard(
                  child: Row(
                    children: [
                      const NeoIcon(NeoSymbol.shield, size: 22),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Gestão de gastos',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Seus dados ficam salvos neste aparelho.',
                              style: TextStyle(color: colors.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      FutureBuilder<String>(
                        future: _version,
                        builder: (context, snapshot) => Text(
                          snapshot.data ?? '…',
                          style: TextStyle(
                            color: colors.onSurfaceVariant,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Avatar circular reutilizável no cabeçalho da tela inicial.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({super.key, required this.preferences, this.size = 48});

  final AppPreferences preferences;
  final double size;

  @override
  Widget build(BuildContext context) => _AvatarImage(
    avatar: preferences.avatar,
    customPath: preferences.customAvatarPath,
    size: size,
    selected: false,
  );
}

class _AvatarImage extends StatelessWidget {
  const _AvatarImage({
    required this.avatar,
    required this.size,
    required this.selected,
    this.customPath,
  });

  final int avatar;
  final String? customPath;
  final double size;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final image = customPath == null
        ? AssetImage('assets/avatars/avatar-${avatar + 1}.png') as ImageProvider
        : FileImage(File(customPath!));
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: size,
      height: size,
      padding: EdgeInsets.all(selected ? 3 : 1.5),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: selected
              ? [accent, const Color(0xffa7a0ff)]
              : [Theme.of(context).colorScheme.outlineVariant, accent],
        ),
        boxShadow: selected
            ? [BoxShadow(color: accent.withValues(alpha: .2), blurRadius: 14)]
            : null,
      ),
      child: ClipOval(
        child: Image(
          image: image,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => ColoredBox(
            color: const Color(0xff252a34),
            child: Center(
              child: Text(
                String.fromCharCode(0x1f431),
                style: TextStyle(fontSize: size * .48),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Theme.of(context).brightness == Brightness.dark
          ? const Color(0xff1c2027)
          : Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(24),
      border: Border.all(
        color: Theme.of(
          context,
        ).colorScheme.outlineVariant.withValues(alpha: .32),
      ),
    ),
    child: Material(
      type: MaterialType.transparency,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: child,
    ),
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.icon, required this.title});
  final NeoSymbol icon;
  final String title;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      NeoIcon(icon, size: 21, color: Theme.of(context).colorScheme.primary),
      const SizedBox(width: 10),
      Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
    ],
  );
}

class _PreferenceSwitch extends StatelessWidget {
  const _PreferenceSwitch({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });
  final NeoSymbol icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile.adaptive(
    contentPadding: EdgeInsets.zero,
    secondary: NeoIcon(icon, size: 21),
    title: Text(title),
    subtitle: Text(subtitle),
    value: value,
    onChanged: onChanged,
  );
}

class _ProfileAction extends StatelessWidget {
  const _ProfileAction({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final NeoSymbol icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(15),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          NeoIcon(icon, size: 22, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const NeoIcon(NeoSymbol.arrowRight, size: 18),
        ],
      ),
    ),
  );
}

class _CardDivider extends StatelessWidget {
  const _CardDivider();
  @override
  Widget build(BuildContext context) => Divider(
    height: 1,
    color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: .3),
  );
}
