function win = layerWindow(parent,series,index,doc,select)
% Independent nonmodal view. Closing this window does not delete the layer.
d = series.Descriptor;
screen = get(groot,'ScreenSize');
width = min(760,screen(3)-60); height = min(720,screen(4)-100);
pos = min(parent.Position(1:2)+[80 30],screen(3:4)-[width height]-[20 65]);
win = uifigure('Name',sprintf('%d   ·   %s   |   MicroScope Lab',index,d.label), ...
    'Position',[max([10 25],pos) width height],'Tag','layerWindow','Visible','off');
try
    navy = [.065 .125 .18];
    grid = uigridlayout(win,[3 1],'RowHeight',{24,'1x',34},'BackgroundColor',navy);
    info = uilabel(grid,'FontColor',[1 1 1],'Interpreter','none');
    ax = uiaxes(grid,'XTick',[],'YTick',[],'XColor','none','YColor','none', ...
        'YDir','reverse','Color',navy,'NextPlot','add','XLim',[.5 d.width+.5],'YLim',[.5 d.height+.5]);
    colormap(ax,gray(256));
    im = image(ax,'CData',doc.Pixels,'CDataMapping','scaled','Tag','resultImage');
    row = uigridlayout(grid,[1 4],'ColumnWidth',{55,88,'1x',210}, ...
        'Padding',[0 0 0 0],'BackgroundColor',navy);
    uilabel(row,'Text','Кадр','FontColor',[1 1 1]);
    frame = uieditfield(row,'numeric','RoundFractionalValues','on','Value',doc.Index, ...
        'Limits',[1 max(2,d.count)],'ValueChangedFcn',@seek,'Tag','resultNumber');
    if d.count==1, frame.Enable = 'off'; end
    uilabel(row,'Text',sprintf('/  %d',d.count),'FontColor',[1 1 1]);
    uibutton(row,'Text','Выбрать в главном окне','Tag','activateResult', ...
        'ButtonPushedFcn',@(~,~) select(index,frame.Value), ...
        'FontColor',[1 1 1],'BackgroundColor',[0 .4 .41]);
    setappdata(win,'reloadFrame',@() seek([],[]));
    paint(doc);
    win.Visible = 'on';
catch e
    delete(win); rethrow(e)
end
    function seek(~,~)
        try
            paint(series.frame(frame.Value));
        catch e
            frame.Value = doc.Index;
            uialert(win,e.message,'Ошибка чтения','Interpreter','none');
        end
    end
    function paint(next)
        doc = next;
        im.CData = doc.Pixels;
        ax.CLim = msl.contrast(doc.Pixels);
        c = doc.Calibration; scale = 'px';
        if ~strcmp(c.unit,'px')
            ax.DataAspectRatio = [1 c.x/c.y 1];
            scale = sprintf('%.6g × %.6g %s/px',c.x,c.y,c.unit);
        else
            ax.DataAspectRatio = [1 1 1];
        end
        info.Text = sprintf('%s   ·   %d × %d   ·   %s   ·   %s',d.label,d.width,d.height,d.type,scale);
    end
end
