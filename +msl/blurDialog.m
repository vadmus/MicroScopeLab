function sigma = blurDialog(parent,descriptor)
% Confirm a single spatial parameter. Closing the dialog cancels the action.
sigma = [];
win = uifigure('Name','Gaussian Blur','WindowStyle','modal','Visible','off', ...
    'Position',[100 100 444 242],'Resize','off','Tag','blurDialog');
guard = onCleanup(@() dispose(win)); %#ok<NASGU>
win.Position(1:2) = max([10 35],parent.Position(1:2)+(parent.Position(3:4)-win.Position(3:4))/2);
g = uigridlayout(win,[5 1],'RowHeight',{24,22,34,'1x',34}, ...
    'Padding',[18 16 18 16],'RowSpacing',7,'BackgroundColor',[1 1 1]);
uilabel(g,'Text',descriptor.label,'FontWeight','bold','FontSize',16,'Interpreter','none');
uilabel(g,'Text','Стандартное отклонение σ в пикселях   ·   0 < σ ≤ 100');
value = uieditfield(g,'numeric','Limits',[0 100],'LowerLimitInclusive','off', ...
    'Value',1,'Tag','sigmaPx');
uilabel(g,'WordWrap','on','Text',sprintf(['Новый слой, %d кадр. Каждый кадр обрабатывается отдельно по X и Y. ' ...
    'Результат откроется в отдельном окне. Для записи выберите File → Save As EMD…'],descriptor.count));
row = uigridlayout(g,[1 2],'Padding',[0 0 0 0],'BackgroundColor',[1 1 1]);
uibutton(row,'Text','Отмена','ButtonPushedFcn',@(~,~) delete(win));
uibutton(row,'Text','Создать слой','Tag','applyBlur','ButtonPushedFcn',@accept, ...
    'BackgroundColor',[0 .4 .41],'FontColor',[1 1 1],'FontWeight','bold');
win.Visible = 'on'; uiwait(win);
    function accept(~,~)
        sigma = value.Value;
        delete(win);
    end
end
function dispose(win)
if isvalid(win), delete(win); end
end
