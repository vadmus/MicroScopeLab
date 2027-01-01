function result = copyDialog(parent,session,originalOnly)
% File modes preview the source. Session mode also includes new results.
result = [];
reader = session.Reader;
c = reader.Catalog;
n = numel(c);
for j=n+1:numel(session.Series), c(j) = session.Series{j}.Descriptor; end
options = {}; modes = {}; plans = {};
notice = 'В EMD сохраняется исходная калибровка. Для переноса ручных настроек используйте экспорт с JSON.';
if originalOnly
    if ~session.SafeGraph, error('msl:UnsafeGraph','%s',session.Reason); end
    add('raw-only','Только исходная серия STEM');
else
    if ~isequal(find(session.Present),1:n)
        add('session','Текущий состав слоёв  ·  включая скрытые');
    end
    add('all','Все слои исходного файла  ·  точная копия');
    if session.SafeGraph
        if any(strcmp({c(1:n).operation},'ImageFilteringOperation'))
            add('no-wiener','Исходный файл без Radial Wiener и его потомков');
        end
        if n>1
            add('raw-only','Только исходная серия STEM');
        end
    else
        notice = ['Выборочная запись недоступна. ' session.Reason '  ' notice];
    end
end
ink = [.08 .17 .23]; teal = [0 .4 .41]; pale = [.94 .96 .97];
win = uifigure('Name','MicroScope Lab   /   Копия EMD','WindowStyle','modal', ...
    'Visible','off','Resize','off','Tag','copyDialog','Position',[100 100 680 504]);
finish = onCleanup(@() closeWindow(win)); %#ok<NASGU>
win.Position(1:2) = max([10 35],parent.Position(1:2)+(parent.Position(3:4)-win.Position(3:4))/2);
g = uigridlayout(win,[8 1],'RowHeight',{27,22,34,146,56,54,26,36}, ...
    'RowSpacing',8,'Padding',[18 16 18 16],'BackgroundColor',[1 1 1]);
uilabel(g,'Text','Какие слои сохранить в новом файле?','FontSize',19,'FontColor',ink,'FontWeight','bold');
[folder,stem,ext] = fileparts(reader.File);
uilabel(g,'Text',[stem ext '    ·    оригинал открыт только для чтения'],'FontColor',teal,'Interpreter','none');
choice = uidropdown(g,'Items',options,'ItemsData',modes,'Value',modes{1},'Tag','copyMode', ...
    'ValueChangedFcn',@refresh);
table = uitable(g,'ColumnName',{'Набор изображений','Кадры','В копии'}, ...
    'ColumnWidth',{330 75 200},'RowName',{},'ColumnEditable',false(1,3));
info = uilabel(g,'WordWrap','on','FontSize',13,'FontColor',ink,'Interpreter','none');
uilabel(g,'Text',notice,'WordWrap','on','FontColor',[.38 .34 .23],'FontSize',12, ...
    'Interpreter','none','Tooltip',notice);
uilabel(g,'Text','Проверка перед сохранением обязательна. Перезапись файлов отключена.', ...
    'FontWeight','bold','FontSize',12,'FontColor',teal);
buttons = uigridlayout(g,[1 3],'ColumnWidth',{134,'1x',195},'Padding',[0 0 0 0],'BackgroundColor',[1 1 1]);
restore = uibutton(buttons,'Text','Вернуть все слои','ButtonPushedFcn',@reset,'BackgroundColor',pale);
if ismember('session',modes), restore.Text = 'Состав сеанса'; end
if originalOnly, choice.Enable = 'off'; restore.Enable = 'off'; end
uibutton(buttons,'Text','Отмена','ButtonPushedFcn',@(~,~) delete(win));
uibutton(buttons,'Text','Сохранить копию…','ButtonPushedFcn',@save,'Tag','confirmCopy', ...
    'BackgroundColor',teal,'FontColor',[1 1 1],'FontWeight','bold');
refresh(); win.Visible = 'on'; uiwait(win);
    function add(modeName,caption)
        try
            preview = session.plan(modeName);
        catch err
            if ~strcmp(modeName,'session'), rethrow(err); end
            notice = ['Сохранение сеанса недоступно. ' err.message '  ' notice];
            return
        end
        modes{end+1} = modeName; options{end+1} = caption; plans{end+1} = preview;
    end
    function refresh(varargin)
        plan = plans{strcmp(modes,choice.Value)};
        ids = [1:n n+find(session.Present(n+1:end))];
        rows = cell(numel(ids),3);
        for row=1:numel(ids)
            i = ids(row);
            state = 'Сохранить';
            if ~ismember(i,plan.included), state = 'Исключить'; end
            if ismember(i,plan.extra), state = 'Добавить · MSL'; end
            if strcmp(c(i).operation,'StemInputOperation'), state = 'Сохранить · защищён'; end
            rows(row,:) = {sprintf('%d   %s',i,c(i).label),c(i).count,state};
        end
        table.Data = rows;
        if ~isempty(plan.extra)
            info.Text = sprintf(['Новых слоёв — %d. Исключено слоёв — %d, аннотаций — %d. ' ...
                'Результаты MSL появятся в /Data/Image. Velox может их не показать.'], ...
                numel(plan.extra),numel(plan.remove),plan.annotations);
        elseif strcmp(plan.mode,'all')
            info.Text = 'Точная копия исходного файла. Изменения состава слоёв из сеанса не войдут в копию.';
        else
            info.Text = sprintf(['Исключаемых наборов — %d. Связанных аннотаций — %d. ' ...
                'Миниатюра будет обновлена. Совместимость изменённой копии с Velox требует проверки.'], ...
                numel(plan.remove),plan.annotations);
        end
    end
    function reset(~,~)
        if ismember('session',modes)
            choice.Value = 'session';
        else
            choice.Value = 'all';
        end
        refresh();
    end
    function save(~,~)
        mode = choice.Value;
        suffixes = struct('session','processed','all','copy','no_wiener','no-wiener','raw_only','raw-only');
        name = [stem '_' suffixes.(strrep(mode,'-','_')) '.emd'];
        [new,where] = uiputfile({'*.emd','Velox EMD (*.emd)'},'Новое имя копии EMD',fullfile(folder,name));
        if isequal(new,0), return; end
        [~,~,endPart] = fileparts(new);
        if isempty(endPart), new = [new '.emd']; end
        target = fullfile(where,new);
        if isfile(target) || isfolder(target)
            uialert(win,'Выберите новое имя. Существующий файл останется без изменений.','Имя занято'); return
        end
        dlg = uiprogressdlg(win,'Title','Копия EMD','Message','Проверка…','Cancelable','on');
        try
            output = msl.saveEMD(session,target,mode,@tick);
            if isequal(plans{strcmp(modes,mode)}.included,find(session.Present))
                session.markSaved();
            end
        catch e
            close(dlg);
            if strcmp(e.identifier,'msl:Cancel')
                info.Text = 'Сохранение отменено. Оригинал не изменён.';
            else
                uialert(win,e.message,'Копия не сохранена','Interpreter','none');
            end
            return
        end
        close(dlg); result = output; delete(win);
        uialert(parent,sprintf('Проверено кадров — %d. Размер копии — %.2f МиБ.\n%s\n\nОткрытым остался оригинал.', ...
            output.framesVerified,output.bytes/2^20,target),'Копия EMD сохранена','Icon','success','Interpreter','none');
        function tick(fraction,message)
            dlg.Value = fraction; dlg.Message = message; drawnow
            if dlg.CancelRequested, error('msl:Cancel','Cancelled.'); end
        end
    end
end
function closeWindow(win)
if isvalid(win), delete(win); end
end
