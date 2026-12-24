import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/plan.dart';
import '../models/plan_template.dart';
import '../providers/plan_provider.dart';
import '../providers/user_provider.dart';
import '../widgets/logout_action.dart';
import 'login_screen.dart';

class SaveTemplateScreen extends StatefulWidget {
  final Plan plan;

  const SaveTemplateScreen({super.key, required this.plan});

  @override
  State<SaveTemplateScreen> createState() => _SaveTemplateScreenState();
}

class _SaveTemplateScreenState extends State<SaveTemplateScreen> {
  late final TextEditingController _name;
  late final TextEditingController _description;
  var _loading = true;
  var _saving = false;
  var _keepHeaderImage = false;
  String? _error;
  TemplateSaveReview? _review;
  final _keepLinks = <String>{};
  final _keepAttachments = <String>{};

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.plan.name);
    _description = TextEditingController();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _endSession() async {
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final navigator = Navigator.of(context);
    planProvider.clearPlans();
    await userProvider.logout();
    if (!mounted) return;
    navigator.pushAndRemoveUntil(
      MaterialPageRoute(builder: (context) => const LoginScreen()),
      (route) => false,
    );
  }

  Future<void> _load() async {
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final review = await planProvider.fetchTemplateSaveReview(
      planId: widget.plan.id,
      token: userProvider.token,
    );
    if (!mounted) return;
    if (review == null && (userProvider.token ?? '').isEmpty) {
      await _endSession();
      return;
    }
    setState(() {
      _loading = false;
      _review = review;
      _error = review == null
          ? (planProvider.writeMessage ?? 'Could not load this plan')
          : null;
    });
  }

  Future<bool> _confirmOverwrite(String name) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Update template'),
        content: Text(
          name.trim().isEmpty
              ? 'Replace the existing template for this plan?'
              : 'Replace the existing template "$name"?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Replace'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final description = _description.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Name is required.');
      return;
    }
    if (description.isEmpty) {
      setState(() => _error = 'Description is required.');
      return;
    }
    final review = _review;
    var overwrite = false;
    if (review != null && (review.existingTemplateId ?? '').isNotEmpty) {
      overwrite = await _confirmOverwrite(review.existingTemplateName);
      if (!overwrite || !mounted) return;
    }
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _saving = true;
      _error = null;
    });
    final status = await planProvider.saveAsTemplate(
      planId: widget.plan.id,
      name: name,
      description: description,
      token: userProvider.token,
      keepHeaderImage: _keepHeaderImage,
      keepLinkIds: _keepLinks.toList(),
      keepAttachmentIds: _keepAttachments.toList(),
      overwrite: overwrite,
    );
    if (!mounted) return;
    if (status == 401) {
      await _endSession();
      return;
    }
    if (status == 409) {
      setState(() {
        _saving = false;
        _error = planProvider.writeMessage ?? 'A template for this plan already exists.';
      });
      return;
    }
    if (status != 200 && status != 201) {
      setState(() {
        _saving = false;
        _error = planProvider.writeMessage ?? 'Could not save this template';
      });
      return;
    }
    messenger.showSnackBar(
      SnackBar(
        content: Text(status == 200 ? 'Template updated' : 'Saved as template'),
      ),
    );
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final review = _review;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Save as template'),
        actions: const [LogoutAction()],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  'The template is stored in the library. It is not added to your plan list. Budget and activity costs are saved as \$0.',
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _name,
                  decoration: const InputDecoration(labelText: 'Template name'),
                ),
                TextField(
                  controller: _description,
                  decoration: const InputDecoration(
                    labelText: 'Description',
                    hintText: 'Used for search',
                  ),
                  maxLines: 3,
                ),
                if (review?.hasTitleImage == true)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Keep the header image'),
                    value: _keepHeaderImage,
                    onChanged: _saving
                        ? null
                        : (value) => setState(
                              () => _keepHeaderImage = value == true,
                            ),
                  ),
                if (review != null &&
                    (review.links.isNotEmpty ||
                        review.attachments.isNotEmpty)) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Links and attachments',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const Text(
                    'Nothing is kept unless you check it. Keep only items that are generic to the activity.',
                  ),
                  for (final link in review.links)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        link.linkName.trim().isEmpty
                            ? link.linkUrl
                            : link.linkName,
                      ),
                      subtitle: Text(
                        [
                          if (link.planLevel) 'Plan link' else link.activityName,
                          link.linkUrl,
                        ].where((part) => part.trim().isNotEmpty).join(' · '),
                      ),
                      value: _keepLinks.contains(link.id),
                      onChanged: _saving
                          ? null
                          : (value) => setState(() {
                                if (value == true) {
                                  _keepLinks.add(link.id);
                                } else {
                                  _keepLinks.remove(link.id);
                                }
                              }),
                    ),
                  for (final file in review.attachments)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(file.filename),
                      subtitle: Text(
                        file.planLevel
                            ? 'Plan attachment'
                            : file.activityName,
                      ),
                      value: _keepAttachments.contains(file.id),
                      onChanged: _saving
                          ? null
                          : (value) => setState(() {
                                if (value == true) {
                                  _keepAttachments.add(file.id);
                                } else {
                                  _keepAttachments.remove(file.id);
                                }
                              }),
                    ),
                ],
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(_error!, style: const TextStyle(color: Colors.red)),
                  ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: _saving || review == null ? null : _save,
                    child: Text(_saving ? 'Saving' : 'Save'),
                  ),
                ),
              ],
            ),
    );
  }
}
